import Foundation

/// Planner for the definite-initialization merge at loop exits (KUU-4843).
public enum LeanLoopExitInitializationPlanner {
    /// `exitEvidence` carries, per reachable exit, whether the variable is
    /// present with the same symbol and initialized on that exit.
    public static func confirmed(exitEvidence: [Bool]) -> Bool {
        if let verdict = LeanParser.loopExitInitialization(flags: exitEvidence.map { $0 ? 1 : 0 }) {
            return verdict == 1
        }
        return fallback(exitEvidence: exitEvidence)
    }

    public static func fallback(exitEvidence: [Bool]) -> Bool {
        exitEvidence.allSatisfy { $0 }
    }
}
