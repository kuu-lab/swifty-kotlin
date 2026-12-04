@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct GCRootClearancePlannerTests {
    @Test
    func liveOutOfBoundsAndUnallocatedRootsAreNotCleared() throws {
        let plan = try #require(LeanGCRootClearancePlanner.plan(
            candidates: [1, 2, 3, 5],
            live: [2],
            slots: [1: 0, 2: 1, 3: 3],
            rootCount: 3
        ))
        #expect(plan == [1])
    }

    @Test
    func sharedSlotsAreConservativelyRejected() throws {
        let plan = try #require(LeanGCRootClearancePlanner.plan(
            candidates: [1, 2], live: [], slots: [1: 0, 2: 0], rootCount: 1
        ))
        #expect(plan == [])
    }

    @Test
    func emptyCandidateSetReturnsEmptyPlan() throws {
        let plan = try #require(LeanGCRootClearancePlanner.plan(
            candidates: [], live: [1], slots: [:], rootCount: 1
        ))
        #expect(plan == [])
    }
}

extension GCRootClearancePlannerTests {
    @Test
    func returnsOnlyDeadCandidatesFromRequestedSubset() {
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [20, 30], live: [30], slots: [10: 0, 20: 1, 30: 2], rootCount: 3
        ) == [20])
    }
}
