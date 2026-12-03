// Runs the iPhone app's analysis pipeline (same Core ML model, preprocessing, and tracker)
// on a Mac. Useful for fixtures, desktop/mobile comparisons, and debugging without a phone.
//
//   swift run -c release vantage-analyze [--compute-units <units>] <model.mlpackage> <video> <detections.jsonl>
//
// `--compute-units` (cpuAndNeuralEngine, all, cpuAndGPU or cpuOnly) picks where Core ML may run
// the model, to compare them; the default is the iPhone's (`Detector.defaultComputeUnits`).
import CoreML
import Foundation
import VantageKit

let usage = "usage: vantage-analyze [--compute-units cpuAndNeuralEngine|all|cpuAndGPU|cpuOnly] "
    + "<model.mlpackage> <video> <detections.jsonl>\n"
var arguments = Array(CommandLine.arguments.dropFirst())
var computeUnits = Detector.defaultComputeUnits
if let flag = arguments.firstIndex(of: "--compute-units") {
    let units: [String: MLComputeUnits] = [
        "cpuAndNeuralEngine": .cpuAndNeuralEngine, "all": .all, "cpuAndGPU": .cpuAndGPU, "cpuOnly": .cpuOnly,
    ]
    guard arguments.indices.contains(flag + 1), let chosen = units[arguments[flag + 1]] else {
        FileHandle.standardError.write(Data(usage.utf8))
        exit(2)
    }
    computeUnits = chosen
    arguments.removeSubrange(flag...(flag + 1))
}
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data(usage.utf8))
    exit(2)
}
let package = URL(fileURLWithPath: arguments[0])
let video = URL(fileURLWithPath: arguments[1])
let output = URL(fileURLWithPath: arguments[2])

do {
    let compiled = try MLModel.compileModel(at: package)
    defer { try? FileManager.default.removeItem(at: compiled) }
    let reporter = ProgressReporter()
    let result = try await VideoAnalyzer().analyze(video: video, model: compiled, destination: output,
                                                   computeUnits: computeUnits) { value in
        await reporter.report(value)
    }
    let summary: [String: Any] = [
        "frames": result.frames, "ball_frames": result.ballFrames,
        "tracked_ball_frames": result.trackedBallFrames,
        "average_ms": result.averageMilliseconds, "width": result.width, "height": result.height,
        "duration_s": result.durationSeconds, "output": output.path,
    ]
    let json = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: json, as: UTF8.self))
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(1)
}

/// Prints progress to stderr in 10% steps.
actor ProgressReporter {
    private var lastDecile = -1
    func report(_ value: Double) {
        let decile = Int(value * 10)
        guard decile != lastDecile else { return }
        lastDecile = decile
        FileHandle.standardError.write(Data("\(decile * 10)%\n".utf8))
    }
}
