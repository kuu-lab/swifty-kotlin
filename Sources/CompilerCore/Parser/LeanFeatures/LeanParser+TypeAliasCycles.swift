import Foundation

extension LeanParser {
    static func typeAliasCycles(in graph: [[Int]]) -> [Int]? {
        guard !graph.isEmpty else { return [] }
        var input: [UInt64] = [UInt64(graph.count)]
        for refs in graph {
            input.append(UInt64(refs.count))
            input.append(contentsOf: refs.map(UInt64.init))
        }
        guard let result = runScan(TypeAliasCyclesInput(words: input)), result.valid != 0 else { return nil }
        guard result.cyclic.allSatisfy({ $0 < UInt64(graph.count) }) else { return nil }
        return result.cyclic.map(Int.init)
    }
}
