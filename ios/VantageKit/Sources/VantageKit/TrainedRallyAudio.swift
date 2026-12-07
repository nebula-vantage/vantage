import AVFoundation
import Foundation

/// Audio columns from the trained rally model's 100 ms feature grid.
enum TrainedRallyAudio {
    private static let sampleRate = 16_000
    private static let samplesPerHop = 80
    private static let hopsPerCell = 20
    private static let hopSeconds = 0.005
    private static let cellSeconds = 0.1
    private static let gapCap = 10.0
    /// A track that never gets louder than −60 dBFS carries no sound to learn from (muted in an
    /// editor, a webcam with its microphone off). The model was trained on real audio and scores
    /// silence as no rally at all, so such a track counts as no usable audio and the net-crossing
    /// detector is kept, as for a video without sound.
    static let silencePeak: Float = 0.001

    // Inclusive band edges, expressed in 200 Hz FFT bins. The two extraction-only
    // bands (b2_6k and b1_4k) never feed a feature.
    private static let bands = [
        ("b1_6k", 5...30), ("b2_8k", 10...40), ("b0_1k", 1...5),
        ("b1_2k", 5...10), ("b2_4k", 10...20), ("b4_8k", 20...40),
    ]

    /// Decodes the audio track that plays; nil indicates no usable audio: none, unreadable, or
    /// silent throughout. Cancellation is propagated rather than treated as missing audio.
    static func columns(url: URL, cellCount: Int) async throws -> [String: [Double]]? {
        try Task.checkCancellation()
        let signals: Signals?
        do {
            signals = try await decode(url)
        } catch {
            try Task.checkCancellation()
            signals = nil
        }
        try Task.checkCancellation()
        guard let signals, !signals.flux.isEmpty, signals.peak >= silencePeak else { return nil }
        return grid(from: signals, count: max(0, cellCount))
    }

    /// Normalized mono PCM at 16 kHz, with no zero-padding for a trailing partial FFT hop.
    static func columns(samples: [Float], cellCount: Int) throws -> [String: [Double]] {
        try Task.checkCancellation()
        guard cellCount > 0 else { return grid(from: Signals(), count: 0) }
        var signals = Signals()
        for (index, sample) in samples.enumerated() {
            if index.isMultiple(of: 8_192) { try Task.checkCancellation() }
            signals.append(sample)
        }
        return grid(from: signals, count: cellCount)
    }

    private static func decode(_ url: URL) async throws -> Signals? {
        let asset = AVURLAsset(url: url)
        guard let track = try await playingTrack(of: asset) else { return nil }
        let reader = try AVAssetReader(asset: asset)
        // Training decodes and quantizes to signed little-endian 16-bit PCM before normalization.
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        defer { if reader.status == .reading { reader.cancelReading() } }

        var signals = Signals()
        var pcm: [Int16] = []
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard appendPCM(sample, scratch: &pcm, signals: &signals) else { return nil }
        }
        return reader.status == .completed ? signals : nil
    }

    /// The first enabled audio track, the one a player hears. Videos from the Camera app on recent
    /// iPhones also hold a disabled spatial-audio track, in no set order (Apple's TN3177).
    private static func playingTrack(of asset: AVURLAsset) async throws -> AVAssetTrack? {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        for track in tracks where try await track.load(.isEnabled) {
            return track
        }
        return tracks.first
    }

    private static func appendPCM(_ sample: CMSampleBuffer, scratch: inout [Int16], signals: inout Signals) -> Bool {
        let frames = CMSampleBufferGetNumSamples(sample)
        if frames == 0 { return true }
        guard let format = CMSampleBufferGetFormatDescription(sample),
              let pcm = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              pcm.mSampleRate == Double(sampleRate), pcm.mChannelsPerFrame == 1,
              pcm.mBytesPerFrame == 2, let block = CMSampleBufferGetDataBuffer(sample) else { return false }
        if scratch.count < frames { scratch = [Int16](repeating: 0, count: frames) }
        let copied = scratch.withUnsafeMutableBytes { bytes in
            guard let address = bytes.baseAddress else { return false }
            return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: frames * 2, destination: address) == 0
        }
        guard copied else { return false }
        for sample in scratch.prefix(frames) {
            signals.append(Float(Int16(littleEndian: sample)) / 32_768)
        }
        return true
    }

    private struct Signals {
        var levels = [[Float]](repeating: [], count: bands.count)
        var flux: [Float] = []
        /// The loudest sample so far, as a fraction of full scale.
        private(set) var peak: Float = 0
        private var frame = [Double](repeating: 0, count: samplesPerHop)
        private var sampleIndex = 0
        private var fft = Spectrum()
        private var previousLogPower = [Double](repeating: 0, count: 41)

        mutating func append(_ sample: Float) {
            peak = max(peak, abs(sample))
            frame[sampleIndex] = Double(sample)
            sampleIndex += 1
            guard sampleIndex == samplesPerHop else { return }
            sampleIndex = 0
            fft.transform(frame)
            for (index, band) in bands.enumerated() {
                var power = 0.0
                for bin in band.1 { power += fft.power[bin] }
                levels[index].append(Float(10 * log10(power + 1e-10)))
            }
            var positiveChange = 0.0
            for bin in 5...40 {
                let logPower = 10 * log10(fft.power[bin] + 1e-10)
                positiveChange += max(0, logPower - previousLogPower[bin])
                previousLogPower[bin] = logPower
            }
            flux.append(flux.isEmpty ? 0 : Float(positiveChange / 36))
        }

        func level(_ band: String) -> [Float] {
            guard let index = bands.firstIndex(where: { $0.0 == band }) else { return [] }
            return levels[index]
        }
    }

    /// Mixed-radix real FFT: five decimated 16-point transforms, then combine only
    /// the unique bins 1...40. No window, normalization, or padding is applied.
    private struct Spectrum {
        private static let reverse = [0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15]
        private static let roots = (0..<samplesPerHop).map { k -> (Double, Double) in
            let theta = -2 * Double.pi * Double(k) / Double(samplesPerHop)
            return (cos(theta), sin(theta))
        }
        private var real = [Double](repeating: 0, count: samplesPerHop)
        private var imag = [Double](repeating: 0, count: samplesPerHop)
        var power = [Double](repeating: 0, count: 41)

        mutating func transform(_ frame: [Double]) {
            for group in 0..<5 {
                let base = group * 16
                for (i, reversed) in Self.reverse.enumerated() {
                    real[base + i] = frame[reversed * 5 + group]
                    imag[base + i] = 0
                }
                for width in [2, 4, 8, 16] {
                    let half = width / 2
                    for start in stride(from: base, to: base + 16, by: width) {
                        for j in 0..<half {
                            let (cosine, sine) = Self.roots[j * (samplesPerHop / width)]
                            let even = start + j, odd = even + half
                            let r = real[odd] * cosine - imag[odd] * sine
                            let s = real[odd] * sine + imag[odd] * cosine
                            real[odd] = real[even] - r
                            imag[odd] = imag[even] - s
                            real[even] += r
                            imag[even] += s
                        }
                    }
                }
            }
            for bin in 1...40 {
                let k = bin % 16
                var r = real[k], s = imag[k]
                for group in 1..<5 {
                    let (cosine, sine) = Self.roots[(bin * group) % samplesPerHop]
                    let index = group * 16 + k
                    r += real[index] * cosine - imag[index] * sine
                    s += real[index] * sine + imag[index] * cosine
                }
                // NumPy's complex64 rFFT and float32 abs/square precede promotion for band sums.
                let magnitude = hypot(Float(r), Float(s))
                power[bin] = Double(magnitude * magnitude)
            }
        }
    }

    private static func grid(from signals: Signals, count: Int) -> [String: [Double]] {
        var columns: [String: [Double]] = [:]
        let shippedRise = rise(signals.level("b1_6k"))
        addOnsetColumns(signals, rise: shippedRise, count: count, to: &columns)

        for band in ["b1_6k", "b0_1k", "b1_2k", "b2_4k", "b4_8k"] {
            let prefix = normalizedCells(signals.level(band), count: count, percentile: 0.2)
            for width in [2, 8] { columns["lvl_\(band)_c\(width)"] = prefix.window(.center, width, mean: true) }
        }
        if let short = columns["lvl_b4_8k_c2"], let long = columns["lvl_b4_8k_c8"] {
            columns["lvl_b4_8k_c2m8"] = zip(short, long).map(-)
        }
        let maxRise = CellSums(hopCells(shippedRise, count: count, maximum: true))
        let flux = normalizedCells(signals.flux, count: count, percentile: 0.2)
        let fluxMax = normalizedCells(signals.flux, count: count, percentile: 0.5, maximum: true)
        for width in [2, 8] {
            columns["maxrise_c\(width)"] = maxRise.window(.center, width, mean: true)
            columns["flux_c\(width)"] = flux.window(.center, width, mean: true)
            columns["fluxmax_c\(width)"] = fluxMax.window(.center, width, mean: true)
        }
        return columns
    }

    private static func addOnsetColumns(
        _ signals: Signals, rise shippedRise: [Float], count: Int, to columns: inout [String: [Double]]
    ) {
        for threshold in [6, 8, 11, 14] {
            let times = onsets(shippedRise, threshold: Float(threshold))
            let prefix = CellSums(cellCounts(times, count: count))
            let name = "on\(threshold)"
            for width in [1, 2, 4, 8] { columns["\(name)_c\(width)"] = prefix.window(.center, width) }
            if threshold == 8 || threshold == 11 {
                addOnsetContext(name, times: times, prefix: prefix, count: count, to: &columns)
            }
            if threshold == 8 {
                let rhythmic = zip(times.dropFirst(), times).compactMap { now, last in
                    (0.5...2.5).contains(now - last) ? now : nil
                }
                let rhythm = CellSums(cellCounts(rhythmic, count: count))
                for width in [4, 8] { columns["rhythm8_c\(width)"] = rhythm.window(.center, width) }
            }
        }
        for band in ["b2_8k", "b1_2k", "b4_8k"] {
            let times = onsets(rise(signals.level(band)), threshold: 9)
            let prefix = CellSums(cellCounts(times, count: count))
            for width in [2, 4] { columns["on9_\(band)_c\(width)"] = prefix.window(.center, width) }
        }
    }

    private static func addOnsetContext(
        _ name: String, times: [Double], prefix: CellSums, count: Int, to columns: inout [String: [Double]]
    ) {
        for width in [2, 4] {
            columns["\(name)_t\(width)"] = prefix.window(.trailing, width)
            columns["\(name)_l\(width)"] = prefix.window(.leading, width)
        }
        let (since, until) = gaps(times, count: count)
        columns["\(name)_since"] = since
        columns["\(name)_until"] = until
        columns["\(name)_gapspan"] = zip(since, until).map { min($0 + $1, gapCap) }
        let long = prefix.window(.center, 16)
        columns["\(name)_c16"] = long
        if let c2 = columns["\(name)_c2"], let c4 = columns["\(name)_c4"], let c8 = columns["\(name)_c8"] {
            columns["\(name)_c2m8"] = zip(c2, c8).map { $0 / 2 - $1 / 8 }
            columns["\(name)_c4m16"] = zip(c4, long).map { $0 / 4 - $1 / 16 }
        }
    }

    private static func rise(_ level: [Float]) -> [Float] {
        guard !level.isEmpty else { return [] }
        return [0] + zip(level.dropFirst(), level).map(-)
    }

    private static func onsets(_ rise: [Float], threshold: Float) -> [Double] {
        var times: [Double] = []
        for i in rise.indices where rise[i] > threshold && (i + 1 == rise.count || rise[i] >= rise[i + 1]) {
            let time = Double(i) * hopSeconds
            // Compare seconds, not hop indices: reference intervals include binary rounding.
            if time - (times.last ?? -.infinity) >= 0.2 { times.append(time) }
        }
        return times
    }

    private static func cellCounts(_ times: [Double], count: Int) -> [Double] {
        var cells = [Double](repeating: 0, count: count)
        for time in times {
            let index = Int(floor(time / cellSeconds))
            if cells.indices.contains(index) { cells[index] += 1 }
        }
        return cells
    }

    private static func gaps(_ times: [Double], count: Int) -> ([Double], [Double]) {
        var since = [Double](repeating: gapCap, count: count)
        var until = since
        var index = 0
        for i in 0..<count {
            let center = (Double(i) + 0.5) * cellSeconds
            while index < times.count && times[index] <= center { index += 1 }
            if index > 0 { since[i] = min(center - times[index - 1], gapCap) }
            if index < times.count { until[i] = min(times[index] - center, gapCap) }
        }
        return (since, until)
    }

    private static func hopCells(_ values: [Float], count: Int, maximum: Bool) -> [Double] {
        let complete = min(values.count / hopsPerCell, count)
        var cells = [Double](repeating: 0, count: count)
        for i in 0..<complete {
            let start = i * hopsPerCell
            let value = maximum ? values[start..<(start + hopsPerCell)].max() ?? 0 : meanOfHops(values, at: start)
            cells[i] = Double(value)
        }
        // The reference repeats the last complete cell, or stays at zero when there was none.
        if complete > 0 && complete < count {
            for i in complete..<count { cells[i] = cells[complete - 1] }
        }
        return cells
    }

    private static func meanOfHops(_ values: [Float], at start: Int) -> Float {
        // NumPy uses eight float32 partial sums, followed by the tail, for a contiguous 20-hop row.
        var pairs = [Float](repeating: 0, count: 4)
        for j in 0..<4 {
            let i = start + 2 * j
            pairs[j] = (values[i] + values[i + 8]) + (values[i + 1] + values[i + 9])
        }
        var sum = (pairs[0] + pairs[1]) + (pairs[2] + pairs[3])
        for i in (start + 16)..<(start + hopsPerCell) { sum += values[i] }
        return sum / Float(hopsPerCell)
    }

    private static func normalizedCells(
        _ values: [Float], count: Int, percentile: Double, maximum: Bool = false
    ) -> CellSums {
        let cells = hopCells(values, count: count, maximum: maximum)
        let sorted = cells.sorted()
        guard !sorted.isEmpty else { return CellSums([]) }
        let rank = Double(sorted.count - 1) * percentile
        let lo = Int(rank), hi = Int(ceil(rank))
        let baseline = sorted[lo] + (sorted[hi] - sorted[lo]) * (rank - Double(lo))
        return CellSums(cells.map { $0 - baseline })
    }

    private enum Alignment { case center, trailing, leading }

    private struct CellSums {
        private let sums: [Double]

        init(_ cells: [Double]) {
            var sums = [0.0]
            sums.reserveCapacity(cells.count + 1)
            for (index, cell) in cells.enumerated() { sums.append(sums[index] + cell) }
            self.sums = sums
        }

        func window(_ shape: Alignment, _ seconds: Int, mean: Bool = false) -> [Double] {
            let width = seconds * 10
            let offset: Int
            switch shape {
            case .center: offset = -width / 2
            case .trailing: offset = 1 - width
            case .leading: offset = 0
            }
            let count = sums.count - 1
            return (0..<count).map { i in
                let lo = max(0, i + offset), hi = min(count, i + offset + width)
                let sum = sums[hi] - sums[lo]
                return mean ? sum / Double(hi - lo) : sum
            }
        }
    }
}
