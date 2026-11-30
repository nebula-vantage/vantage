import CoreML
import Vision
import CoreImage
import CoreVideo
import Foundation

/// Confined to the analyzer actor. Matches square Ultralytics letterboxing:
/// RGB input, 114 padding, centered rounded resize, no extra NMS for YOLO26.
public final class Detector {
    private let request: VNCoreMLRequest
    /// Every frame is new, so cached intermediates would only hold memory.
    private let context = CIContext(options: [.cacheIntermediates: false])
    /// The letterboxed frames, rendered into recycled IOSurface-backed buffers in the model's own
    /// input format, so a frame costs no new 1280² image and Vision hands it to the model as is.
    private let pool: CVPixelBufferPool
    /// What `CIContext.createCGImage` used to render the frames in, so the pixels are the same.
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let size: Int
    /// Model class index -> canonical DetectionClass ID, from the model's `names` metadata.
    public let classMap: [Int: Int]
    /// Minimum ball confidence for this model (`vantage_ball_confidence` metadata, default 0.10).
    public let ballConfidence: Double

    /// Where Core ML may run the model: the Neural Engine, with the CPU for anything it can't run.
    /// Not `.all`, in the Simulator either. The Simulator's Core ML has no GPU engine ("Espresso
    /// compiled without MPSGraph engine"), so `.all` there falls back to a slower CPU path: 209 ms
    /// a frame against 67 ms (10 s clip, iPhone 18 Pro Simulator, iOS 27.0). On a Mac, `.all`
    /// places the model on the Neural Engine just as this does, with identical detections and no
    /// speed-up. `vantage-analyze --compute-units` compares them.
    public static let defaultComputeUnits: MLComputeUnits = .cpuAndNeuralEngine

    public init(url: URL, computeUnits: MLComputeUnits = Detector.defaultComputeUnits) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits
        let model = try MLModel(contentsOf: url, configuration: configuration)
        guard let constraint = model.modelDescription.inputDescriptionsByName["image"]?.imageConstraint,
              constraint.pixelsWide == constraint.pixelsHigh else {
            throw AnalysisError.message("Expected a square image-input model.")
        }
        size = constraint.pixelsWide
        let metadata = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String] ?? [:]
        guard let names = metadata["names"] else {
            throw AnalysisError.message("Model has no class-name metadata. Export it with tools/coreml/export_model.py.")
        }
        classMap = DetectionClass.canonicalMap(namesMetadata: names)
        ballConfidence = metadata["vantage_ball_confidence"].flatMap(Double.init) ?? 0.10
        guard Set(classMap.values).contains(DetectionClass.ball) else {
            throw AnalysisError.message("Model has no ball class (expected 'sports ball', 'ball', or 'pickleball').")
        }
        request = VNCoreMLRequest(model: try VNCoreMLModel(for: model))
        request.imageCropAndScaleOption = .scaleFill
        // BGRA is what Ultralytics' Core ML export asks for; another format Vision converts to.
        let format = constraint.pixelFormatType == 0 ? kCVPixelFormatType_32BGRA : constraint.pixelFormatType
        let attributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: format,
            kCVPixelBufferWidthKey: size,
            kCVPixelBufferHeightKey: size,
            kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any]() as CFDictionary,
        ]
        var pool: CVPixelBufferPool?
        guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess,
              let pool else {
            throw AnalysisError.message("Could not prepare video frames for analysis.")
        }
        self.pool = pool
    }

    public func detect(_ image: CIImage) throws -> [Detection] {
        // Double, not CGFloat: mixing the two lets each compiler pick a conversion direction, and
        // some picked CGFloat for `box`, which can't be passed as [Double].
        let width = Double(image.extent.width), height = Double(image.extent.height)
        let gain = min(Double(size)/width, Double(size)/height)
        let resizedWidth = (width*gain).rounded(.toNearestOrEven)
        let resizedHeight = (height*gain).rounded(.toNearestOrEven)
        let left = ((Double(size)-resizedWidth)/2-0.1).rounded()
        let top = ((Double(size)-resizedHeight)/2-0.1).rounded()
        let bottom = Double(size)-resizedHeight-top
        let originAdjusted = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
        let resized = originAdjusted.transformed(by: .init(scaleX: resizedWidth/width, y: resizedHeight/height))
            .transformed(by: .init(translationX: left, y: bottom))
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let background = CIImage(color: CIColor(red: 114/255.0, green: 114/255.0, blue: 114/255.0)).cropped(to: bounds)
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let input = buffer else {
            throw AnalysisError.message("Could not prepare video frame.")
        }
        context.render(resized.composited(over: background), to: input, bounds: bounds, colorSpace: colorSpace)
        try VNImageRequestHandler(cvPixelBuffer: input, orientation: .up).perform([request])
        let arrays = (request.results as? [VNCoreMLFeatureValueObservation])?.compactMap { $0.featureValue.multiArrayValue } ?? []
        guard let output = arrays.first(where: { $0.shape.count == 3 && $0.shape[0].intValue == 1 && $0.shape[2].intValue == 6 }) else {
            throw AnalysisError.message("Expected YOLO26 NMS-free output [1, N, 6]. Re-export with tools/coreml/export_model.py.")
        }
        var detections: [Detection] = []
        Self.forEachRow(of: output) { values in
            guard values.allSatisfy({ $0.isFinite }), values[4] >= 0.10 else { return }
            guard let cls = classMap[Int(values[5])] else { return }
            if cls == DetectionClass.ball && values[4] < ballConfidence { return }
            let box: [Double] = [max(0, min(width, (values[0]-left)/gain)),
                                 max(0, min(height, (values[1]-top)/gain)),
                                 max(0, min(width, (values[2]-left)/gain)),
                                 max(0, min(height, (values[3]-top)/gain))]
            guard box[2] > box[0], box[3] > box[1] else { return }
            detections.append(Detection(classID: cls, confidence: values[4], box: box))
        }
        return detections
    }

    /// Calls `body` with each row of a [1, N, 6] output as six Doubles, in row order. Float32,
    /// Float16 and Float64 arrays are read straight from their memory, following the array's
    /// strides (the Neural Engine can pad rows); any other type through `MLMultiArray`'s subscript.
    /// Either way a value is the exact Double of what the model wrote, as `NSNumber.doubleValue` gives.
    static func forEachRow(of output: MLMultiArray, _ body: ([Double]) -> Void) {
        let rows = output.shape[1].intValue
        let strides = output.strides.map(\.intValue)
        var values = [Double](repeating: 0, count: 6)
        func read<T: MLShapedArrayScalar>(_ type: T.Type, _ convert: (T) -> Double) -> Bool {
            output.withUnsafeBufferPointer(ofType: type) { storage in
                // Every element this reads must lie inside the storage, padding or not.
                guard rows > 0, strides.allSatisfy({ $0 >= 0 }),
                      (rows - 1) * strides[1] + 5 * strides[2] < storage.count else { return false }
                for row in 0..<rows {
                    for column in 0..<6 { values[column] = convert(storage[row * strides[1] + column * strides[2]]) }
                    body(values)
                }
                return true
            }
        }
        switch output.dataType {
        case .float32 where read(Float.self, { Double($0) }): return
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        // Half-precision outputs, as a model exported in float16 gives. (No Float16 on Intel Macs.)
        case .float16 where read(Float16.self, { Double($0) }): return
        #endif
        case .double where read(Double.self, { $0 }): return
        default:
            for row in 0..<rows {
                for column in 0..<6 {
                    values[column] = output[[0, NSNumber(value: row), NSNumber(value: column)]].doubleValue
                }
                body(values)
            }
        }
    }
}
