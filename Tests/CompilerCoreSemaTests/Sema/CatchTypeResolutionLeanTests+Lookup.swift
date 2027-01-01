@testable import CompilerCore
import Testing

extension CatchTypeResolutionLeanTests {
    @Test
    func catchTypeResolutionSkipsUnneededLookups() {
        var queries = 0
        func resolve(_ present: Bool, _ resolved: Bool, _ count: Int) -> LeanParser.CatchTypeResolution? {
            LeanParser.resolveCatchType(hasType: present, typeResolved: resolved, pathLength: count) { _ in
                queries += 1
                return true
            }
        }
        #expect(resolve(false, true, 3) == .missingType)
        #expect(resolve(true, false, 3) == .unresolved)
        #expect(resolve(true, true, 0) == .resolved)
        #expect(resolve(true, true, 1) == .resolved)
        #expect(queries == 0)
        #expect(resolve(true, true, 3) == .resolved)
        #expect(queries == 1)
        #expect(LeanParser.CatchTypeResolution(rawValue: .max) == nil)
    }

    @Test(arguments: [0, 1, 2, 3, 4])
    func nestedCatchLookupStopsAtFirstMiss(firstMiss: Int) {
        var trace: [String] = []
        let result = LeanParser.resolveCatchType(hasType: true, typeResolved: true, pathLength: 4) { query in
            switch query {
            case .exact:
                trace.append("exact")
                return false
            case .scopeRoot:
                trace.append("root")
                let nested = LeanParser.resolveCatchType(hasType: true, typeResolved: true, pathLength: 2) { step in
                    if case .exact = step { return true }
                    return false
                }
                #expect(nested == .resolved)
                return firstMiss != 0
            case let .member(index):
                trace.append("member \(index)")
                return index != firstMiss
            }
        }
        #expect(result == (firstMiss == 4 ? .resolved : .unresolved))
        let allQueries = ["exact", "root", "member 1", "member 2", "member 3"]
        #expect(trace == Array(allQueries.prefix(firstMiss + 2)))
    }
}
