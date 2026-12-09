import Foundation

extension LeanParser {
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
        guard let result = runScan(
            InlineRecursiveCalleesInput(words: input),
            capacityBoost: graph.count + 4
        ), result.valid != 0, result.positions.count <= graph.count else { return nil }
        var positions: [Int] = []
        positions.reserveCapacity(result.positions.count)
        for word in result.positions {
            guard let position = Int(exactly: word), position >= 0, position < graph.count else { return nil }
            positions.append(position)
        }
        return positions
    }
}
