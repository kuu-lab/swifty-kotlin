import Foundation

/// Planner for the definite-initialization merge at loop exits (KUU-4843).
public enum LeanLoopExitInitializationPlanner {
    /// `exitEvidence` carries, per reachable exit, whether the variable is
    /// present with the same symbol and initialized on that exit.
    public static func confirmed(exitEvidence: [Bool]) -> Bool {
        let words = [UInt64(exitEvidence.count)] + exitEvidence.map { $0 ? 1 : UInt64(0) }
        if let result = LeanParser.runScan(LoopExitInitializationInput(words: words)), result.valid != 0 {
            return result.confirmed != 0
        }
        return fallback(exitEvidence: exitEvidence)
    }

    public static func fallback(exitEvidence: [Bool]) -> Bool {
        exitEvidence.allSatisfy { $0 }
    }
}
