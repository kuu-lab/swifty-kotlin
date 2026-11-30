@testable import CompilerCore
import Testing

@Suite
struct GCRootClearancePlannerTests {
    @Test
    func liveOutOfBoundsAndUnallocatedRootsAreNotCleared() throws {
        let plan = try #require(LeanGCRootClearancePlanner.plan(
            candidates: [1, 2, 3, 4, 5],
            live: [2],
            slots: [1: 0, 2: 1, 3: 3, 4: 1],
            rootCount: 3
        ))
        #expect(plan == [1, 4])
    }

    @Test
    func emptyCandidateSetReturnsEmptyPlan() throws {
        let plan = try #require(LeanGCRootClearancePlanner.plan(
            candidates: [], live: [1], slots: [:], rootCount: 1
        ))
        #expect(plan == [])
    }
}
