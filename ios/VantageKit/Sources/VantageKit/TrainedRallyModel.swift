import Foundation

/// Inference for the frozen sklearn histogram-boosting and logistic-context export.
/// The input is one row per 100 ms, in the export's `featureNames` order.
struct TrainedRallyModel: Sendable {
    let featureNames: [String]
    private let forest: Forest
    private let context: Logistic

    private struct Export: Decodable {
        let type: String
        let stage1: Forest
        let stage2: Logistic
    }

    private struct Forest: Decodable, Sendable {
        let type: String
        let features: [String]
        let baseline: Double
        let trees: [Tree]
    }

    private struct Tree: Decodable, Sendable {
        let featureIndex: [Int]
        let threshold: [Double]
        let left: [Int]
        let right: [Int]
        let isLeaf: [Int]
        let value: [Double]
        let missingGoToLeft: [Int]

        private enum CodingKeys: String, CodingKey {
            case featureIndex = "feature_idx"
            case threshold = "num_threshold"
            case left, right
            case isLeaf = "is_leaf"
            case value
            case missingGoToLeft = "missing_go_to_left"
        }

        func isValid(featureCount: Int) -> Bool {
            let count = value.count
            guard count > 0, [featureIndex, left, right, isLeaf, missingGoToLeft].allSatisfy({ $0.count == count }),
                  threshold.count == count, value.allSatisfy(\.isFinite),
                  threshold.allSatisfy(\.isFinite) else { return false }
            return value.indices.allSatisfy { i in
                isLeaf[i] == 1 || (isLeaf[i] == 0 && (0..<featureCount).contains(featureIndex[i])
                    && left[i] > i && left[i] < count && right[i] > i && right[i] < count
                    && (0...1).contains(missingGoToLeft[i]))
            }
        }

        func predict(_ row: [Float]) -> Double {
            var node = 0
            while isLeaf[node] == 0 {
                let x = Double(row[featureIndex[node]])
                let goesLeft = x.isNaN ? missingGoToLeft[node] == 1 : x <= threshold[node]
                node = goesLeft ? left[node] : right[node]
            }
            return value[node]
        }
    }

    private struct Logistic: Decodable, Sendable {
        let type: String
        let features: [String]
        let mean: [Double]
        let scale: [Double]
        let coef: [Double]
        let intercept: Double
    }

    private static let windows: [(kind: Character, seconds: Int)] = [
        ("c", 1), ("c", 2), ("c", 4), ("c", 8), ("c", 16), ("c", 32),
        ("t", 2), ("l", 2), ("t", 4), ("l", 4), ("t", 8), ("l", 8),
    ]

    enum InvalidModel: Error { case export, featureGrid }

    init(data: Data) throws {
        let decoded = try JSONDecoder().decode(Export.self, from: data)
        let forest = decoded.stage1
        let context = decoded.stage2
        let names = ["logit"] + Self.windows.map { "logit_\($0.kind)\($0.seconds)" }
        guard decoded.type == "stack", forest.type == "gradient_boosted_trees",
              !forest.features.isEmpty, Set(forest.features).count == forest.features.count,
              forest.baseline.isFinite, !forest.trees.isEmpty,
              forest.trees.allSatisfy({ $0.isValid(featureCount: forest.features.count) }),
              context.type == "logistic_regression", context.features == names,
              [context.mean, context.scale, context.coef].allSatisfy({
                  $0.count == names.count && $0.allSatisfy(\.isFinite)
              }), context.scale.allSatisfy({ $0 > 0 }), context.intercept.isFinite else {
            throw InvalidModel.export
        }
        featureNames = forest.features
        self.forest = forest
        self.context = context
    }

    func probabilities(rows: [[Float]]) throws -> [Double] {
        guard rows.allSatisfy({ $0.count == featureNames.count }) else { throw InvalidModel.featureGrid }
        var logits: [Double] = []
        logits.reserveCapacity(rows.count)
        var prefix = [0.0]
        prefix.reserveCapacity(rows.count + 1)
        for (i, row) in rows.enumerated() {
            if i.isMultiple(of: 256) { try Task.checkCancellation() }
            let score = forest.trees.reduce(forest.baseline) { $0 + $1.predict(row) }
            let p = min(max(Self.sigmoid(score), 0.0001), 0.9999)
            let value = log(p / (1 - p))
            logits.append(value)
            prefix.append(prefix[i] + value)
        }
        return logits.indices.map { i in
            var score = context.intercept + contribution(logits[i], at: 0)
            for (j, window) in Self.windows.enumerated() {
                let width = window.seconds * 10
                let left = window.kind == "c" ? i - width / 2 : window.kind == "t" ? i - width + 1 : i
                let lo = max(0, left), hi = min(logits.count, left + width)
                let mean = (prefix[hi] - prefix[lo]) / Double(hi - lo)
                score += contribution(mean, at: j + 1)
            }
            return Self.sigmoid(score)
        }
    }

    /// The frozen validation recipe: threshold at 0.3, merge gaps ≤1 s, drop runs <1 s.
    static func intervals(probabilities: [Double], duration: Double) -> [Range<Double>] {
        guard duration.isFinite, duration > 0 else { return [] }
        let step = 0.1
        var merged: [(Double, Double)] = []
        var start: Int?
        for i in 0...probabilities.count {
            if i < probabilities.count, probabilities[i] >= 0.3 {
                if start == nil { start = i }
            } else if let first = start {
                let low = Double(first) * step, high = Double(i) * step
                if let last = merged.last, low - last.1 <= 1.0 {
                    merged[merged.count - 1] = (last.0, high)
                } else {
                    merged.append((low, high))
                }
                start = nil
            }
        }
        return merged.compactMap { low, high in
            guard high - low >= 1.0, low < duration else { return nil }
            return low..<min(high, duration)
        }
    }

    private func contribution(_ x: Double, at i: Int) -> Double {
        (x - context.mean[i]) / context.scale[i] * context.coef[i]
    }

    private static func sigmoid(_ x: Double) -> Double { 1 / (1 + exp(-x)) }
}
