#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct NativeVTableRootABIMigrationTests {
    private func candidate(
        slot: Int,
        distance: Int?,
        symbol: Int32,
        hasRecoverableABI: Bool = true
    ) -> NativeVTableRootABICandidate {
        NativeVTableRootABICandidate(
            slot: slot,
            nominalDistance: distance,
            symbol: SymbolID(rawValue: symbol),
            hasRecoverableABI: hasRecoverableABI
        )
    }

    @Test
    func fartherRecoverableDeclarationWins() {
        let candidates = [candidate(slot: 4, distance: 0, symbol: 90),
                          candidate(slot: 4, distance: 2, symbol: 3)]
        #expect(NativeVTableRootABIPlanner.selectionIndex(slot: 4, candidates: candidates) == 1)
    }

    @Test
    func slotABIPresenceAndSymbolIDBreakTies() {
        let candidates = [
            candidate(slot: 4, distance: 3, symbol: 8),
            candidate(slot: 5, distance: 9, symbol: 100),
            candidate(slot: 4, distance: nil, symbol: 101),
            candidate(slot: 4, distance: 9, symbol: 102, hasRecoverableABI: false),
            candidate(slot: 4, distance: 3, symbol: 9),
        ]
        #expect(NativeVTableRootABIPlanner.selectionIndex(slot: 4, candidates: candidates) == 4)
    }

    @Test
    func noEligibleCandidateLeavesTheCallSiteFallbackToSwift() {
        let candidates = [
            candidate(slot: 5, distance: 2, symbol: 1),
            candidate(slot: 4, distance: 4, symbol: 2, hasRecoverableABI: false),
            candidate(slot: 4, distance: nil, symbol: 3),
        ]
        #expect(NativeVTableRootABIPlanner.selectionIndex(slot: 4, candidates: candidates) == nil)
    }
}
#endif
