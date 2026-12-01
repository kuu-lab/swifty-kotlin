import Foundation

public enum LeanCoroutineLivenessPlanner {
    public static func solve(
        successors: [[Int]],
        uses: [[Int]],
        defs: [[Int]],
        variableCount: Int
    ) -> (liveIn: [[Int]], liveOut: [[Int]])? {
        guard variableCount >= 0,
              successors.allSatisfy({ $0.allSatisfy { $0 >= 0 } }),
              uses.allSatisfy({ $0.allSatisfy { $0 >= 0 } }),
              defs.allSatisfy({ $0.allSatisfy { $0 >= 0 } })
        else { return nil }
        guard let result = LeanParser.computeCoroutineLiveness(
            successors: successors.map { $0.map(UInt.init) },
            uses: uses.map { $0.map(UInt.init) },
            defs: defs.map { $0.map(UInt.init) },
            variableCount: variableCount
        ) else { return nil }
        return (
            liveIn: result.liveIn.map { $0.compactMap(Int.init) },
            liveOut: result.liveOut.map { $0.compactMap(Int.init) }
        )
    }
}
