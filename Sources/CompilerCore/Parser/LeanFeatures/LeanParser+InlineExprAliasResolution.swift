import Foundation

extension LeanParser {
    /// Resolves one KIR expression alias through the Lean finite functional-graph
    /// walker. Swift compacts the arbitrary signed expression IDs to contiguous
    /// node indexes; `nodeCount` is the terminal sentinel in the FFI stream.
    static func inlineExprAliasResolve(of expr: KIRExprID, aliases: [KIRExprID: KIRExprID]) -> KIRExprID? {

        var nodeSet = Set<KIRExprID>()
        nodeSet.insert(expr)
        for (source, target) in aliases {
            nodeSet.insert(source)
            nodeSet.insert(target)
        }
        let nodes = nodeSet.sorted { $0.rawValue < $1.rawValue }
        var indexes: [KIRExprID: Int] = [:]
        indexes.reserveCapacity(nodes.count)
        for (index, node) in nodes.enumerated() {
            indexes[node] = index
        }
        guard let start = indexes[expr] else { return nil }

        var input: [UInt64] = [UInt64(nodes.count), UInt64(start)]
        input.reserveCapacity(nodes.count + 2)
        for node in nodes {
            if let target = aliases[node], let targetIndex = indexes[target] {
                input.append(UInt64(targetIndex))
            } else {
                input.append(UInt64(nodes.count))
            }
        }

        guard let result = runScan(
            InlineExprAliasResolutionInput(words: input),
            capacityBoost: 4
        ), result.valid != 0, result.resolved < UInt64(nodes.count) else { return nil }
        return nodes[Int(result.resolved)]
    }
}
