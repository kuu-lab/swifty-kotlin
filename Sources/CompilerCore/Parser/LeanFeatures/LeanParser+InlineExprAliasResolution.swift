import Foundation

extension LeanParser {
    private typealias InlineExprAliasResolve = @convention(c) (UnsafePointer<UInt64>, Int) -> UInt64

    private static let inlineExprAliasResolveEntry = featureSymbol(
        "kswiftk_lean_parser_inline_expr_alias_resolve", as: InlineExprAliasResolve.self
    )

    /// Resolves one KIR expression alias through the Lean finite functional-graph
    /// walker. Swift compacts the arbitrary signed expression IDs to contiguous
    /// node indexes; `nodeCount` is the terminal sentinel in the FFI stream.
    static func inlineExprAliasResolve(of expr: KIRExprID, aliases: [KIRExprID: KIRExprID]) -> KIRExprID? {
        guard let resolve = inlineExprAliasResolveEntry else { return nil }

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

        let resolved = input.withUnsafeBufferPointer { buffer in
            resolve(buffer.baseAddress!, buffer.count)
        }
        guard resolved != UInt64.max, resolved < UInt64(nodes.count) else { return nil }
        return nodes[Int(resolved)]
    }
}
