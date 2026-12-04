import Foundation

extension LeanParser {
    private static let inlineRecursiveCalleesEntry = featureSymbol(
        "kswiftk_lean_parser_inline_recursive_callees", as: WordPlan.self
    )

    /// Runs the Lean recursion-reachability calculation over an adjacency list.
    /// Input and result positions index the caller's node table.
    static func inlineRecursiveCallees(in graph: [[Int]]) -> [Int]? {
        guard !graph.isEmpty else { return [] }
        guard graph.count <= Int32.max else { return nil }
        var input: [UInt64] = [UInt64(graph.count)]
        input.reserveCapacity(graph.reduce(1) { $0 + $1.count + 1 })
        for targets in graph {
            input.append(UInt64(targets.count))
            for target in targets {
                guard target >= 0, target < graph.count else { return nil }
                input.append(UInt64(target))
            }
        }
        guard let entry = inlineRecursiveCalleesEntry else { return nil }
        var output = Array(repeating: UInt64.max, count: graph.count)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(graph.count) else { return nil }
        var positions: [Int] = []
        positions.reserveCapacity(Int(count))
        for word in output[0..<Int(count)] {
            guard let position = Int(exactly: word), position >= 0, position < graph.count else { return nil }
            positions.append(position)
        }
        return positions
    }
}
