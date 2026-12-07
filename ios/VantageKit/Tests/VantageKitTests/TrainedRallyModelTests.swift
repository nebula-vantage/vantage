import Foundation
import Testing
@testable import VantageKit

struct TrainedRallyModelTests {
    private func model(left: Int = 1, contextCoefficient: Double = 0) throws -> TrainedRallyModel {
        let contextNames = ["logit", "logit_c1", "logit_c2", "logit_c4", "logit_c8", "logit_c16", "logit_c32",
                            "logit_t2", "logit_l2", "logit_t4", "logit_l4", "logit_t8", "logit_l8"]
        var coef = [Double](repeating: 0, count: contextNames.count)
        coef[0] = 1
        coef[7] = contextCoefficient
        let fixture: [String: Any] = [
            "type": "stack",
            "stage1": ["type": "gradient_boosted_trees", "features": ["x"], "baseline": 0, "trees": [[
                "feature_idx": [0, 0, 0], "num_threshold": [2, 0, 0], "left": [left, 0, 0], "right": [2, 0, 0],
                "is_leaf": [0, 1, 1], "value": [0, -1, 1], "missing_go_to_left": [1, 0, 0],
            ]]],
            "stage2": ["type": "logistic_regression", "features": contextNames, "coef": coef,
                       "mean": Array(repeating: 0, count: contextNames.count),
                       "scale": Array(repeating: 1, count: contextNames.count), "intercept": 0],
        ]
        return try TrainedRallyModel(data: JSONSerialization.data(withJSONObject: fixture))
    }

    @Test func thresholdAndMissingDirection() throws {
        let scores = try model().probabilities(rows: [[2], [3], [.nan]])
        #expect(abs(scores[0] - 0.2689414213699951) < 1e-12)
        #expect(abs(scores[1] - 0.7310585786300049) < 1e-12)
        #expect(scores[2] == scores[0])
    }

    @Test func contextDoesNotZeroPadAtClipStart() throws {
        let scores = try model(contextCoefficient: 1).probabilities(rows: [[1], [3]])
        #expect(abs(scores[0] - 0.11920292202211755) < 1e-12)
        #expect(abs(scores[1] - 0.7310585786300049) < 1e-12)
    }

    @Test func rejectsCyclesAndInvalidFeatureDimensions() throws {
        #expect(throws: TrainedRallyModel.InvalidModel.export) { try model(left: 0) }
        let valid = try model()
        #expect(throws: TrainedRallyModel.InvalidModel.featureGrid) { try valid.probabilities(rows: [[]]) }
    }

    @Test func frozenIntervalRecipeMergesThenFiltersAndClamps() {
        let probabilities = Array(repeating: 0.3, count: 7) + Array(repeating: 0.1, count: 5)
            + Array(repeating: 0.4, count: 4) + Array(repeating: 0.2, count: 11)
            + Array(repeating: 0.4, count: 3)
        #expect(TrainedRallyModel.intervals(probabilities: probabilities, duration: 1.55) == [0..<1.55])
        #expect(TrainedRallyModel.intervals(probabilities: probabilities, duration: 3) == [0..<1.6])
    }
}
