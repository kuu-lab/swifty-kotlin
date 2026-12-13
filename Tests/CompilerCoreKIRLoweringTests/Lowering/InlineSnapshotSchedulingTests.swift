#if canImport(Testing)
@testable import CompilerCore
import Testing

struct InlineSnapshotSchedulingTests {
    @Test
    func leanVisitsEachSnapshotOnceAndExpandsAffectedCallersInPostorder() throws {
        let caller = SymbolID(rawValue: .min)
        let lambda = SymbolID(rawValue: -1)
        let imported = SymbolID(rawValue: .max)
        let untouched = SymbolID(rawValue: 0)
        let dependencies: [SymbolID: [LeanParser.InlineSnapshotDependency]] = [
            caller: [(lambda, false)],
            lambda: [(caller, false), (imported, true), (imported, false)],
        ]
        var visits: [SymbolID] = []

        let order = try #require(LeanParser.inlineSnapshotSchedule(roots: [caller, untouched, lambda]) { symbol in
            visits.append(symbol)
            return dependencies[symbol, default: []]
        })

        #expect(visits == [caller, lambda, imported, untouched])
        #expect(order == [lambda, caller])
    }
}
#endif
