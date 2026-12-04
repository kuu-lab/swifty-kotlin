import Testing

@testable import CompilerCore

@Suite("Finally cleanup planner")
struct FinallyCleanupPlannerTests {
    @Test("Lean cleanup indices match legacy fallback across scope shapes")
    func leanCleanupMatchesLegacyFallback() {
        for length in 0 ..< 8 {
            for mask in 0 ..< (1 << length) {
                let flags = (0 ..< length).map { (mask >> $0) & 1 == 1 }
                for cutoff in 0 ... length {
                    let lean = LeanFinallyCleanupPlanner.cleanupIndices(
                        scopeIsFunction: flags, destinationPosition: cutoff
                    )
                    let fallback = LeanFinallyCleanupPlanner.fallbackCleanupIndices(
                        scopeIsFunction: flags, destinationPosition: cutoff
                    )
                    #expect(lean == fallback)
                }
            }
        }
    }

    @Test("each exited finally scope appears exactly once, inner scopes included")
    func eachFinallyAppearsOnce() {
        let flags = [false, true, false, false, true, false]
        let indices = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
            scopeIsFunction: flags, destinationPosition: 1
        )
        #expect(indices == [2, 3, 5])
        #expect(Set(indices).count == indices.count)
    }

    @Test("scopes at or before the destination are preserved")
    func nonExitedScopesPreserved() {
        let flags = [false, false, false]
        let indices = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
            scopeIsFunction: flags, destinationPosition: 2
        )
        #expect(indices == [2])
        let preserved = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
            scopeIsFunction: flags, destinationPosition: 3
        )
        #expect(preserved == [])
        let all = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
            scopeIsFunction: flags, destinationPosition: 0
        )
        #expect(all == [0, 1, 2])
    }

    @Test("function scopes are never cleanup targets")
    func functionScopesSkipped() {
        let flags = [true, true, true]
        let indices = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
            scopeIsFunction: flags, destinationPosition: 0
        )
        #expect(indices == [])
    }
}

private extension LeanFinallyCleanupPlanner {
    static func fallbackCleanupIndices(scopeIsFunction: [Bool], destinationPosition: Int) -> [Int] {
        var indices: [Int] = []
        for (index, isFunction) in scopeIsFunction.enumerated() where index >= destinationPosition && !isFunction {
            indices.append(index)
        }
        return indices
    }
}
