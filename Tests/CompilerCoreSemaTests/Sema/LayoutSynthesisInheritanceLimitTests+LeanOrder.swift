#if canImport(Testing)
@testable import CompilerCore
import Testing

extension LayoutSynthesisInheritanceLimitTests {
    @Test
    func leanOrderPreservesMixedGraphVisitAndDiagnosticOrder() throws {
        // 0 depends on 1 and 2. The 0–1 cycle must not reverse the other edges.
        // 3 is a shared parent, and the input repeats the back edge and root.
        let graph: [[Int32]] = [[1, 2], [0, 0, 3], [3], [], [4]]
        var events: [String] = []
        let order = try #require(LeanParser.nominalLayoutOrder(
            roots: [0, 4, 0, 1, 2, 3].map { SymbolID(rawValue: $0) },
            maxDepth: 10, maxTypes: 10,
            parents: { node in
                events.append("parents \(node.rawValue)")
                return graph[Int(node.rawValue)].map { SymbolID(rawValue: $0) }
            },
            report: { issue, target in events.append("\(issue) \(target.rawValue)") }
        ))

        #expect(order.map(\.rawValue) == [3, 1, 2, 0, 4])
        #expect(events == ["parents 0", "parents 1", "cycle 0", "parents 3", "parents 2", "parents 4", "cycle 4"])
    }

    @Test
    func leanOrderDoesNotLoadRejectedParents() throws {
        let graph: [[Int32]] = [[1, 2], [3, 4], [], [], []]
        var events: [String] = []
        let order = try #require(LeanParser.nominalLayoutOrder(
            roots: [0, 1, 2, 3, 4].map { SymbolID(rawValue: $0) },
            maxDepth: 2, maxTypes: 2,
            parents: { node in
                events.append("parents \(node.rawValue)")
                return graph[Int(node.rawValue)].map { SymbolID(rawValue: $0) }
            },
            report: { issue, target in events.append("\(issue) \(target.rawValue)") }
        ))

        #expect(order.map(\.rawValue) == [1, 0])
        #expect(events == ["parents 0", "parents 1", "depth 3", "count 2"])
    }
}
#endif
