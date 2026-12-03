import Foundation

extension LeanParser {
    private static let typeAliasCyclesEntry = featureSymbol("kswiftk_lean_parser_type_alias_cycles", as: ComputeTypeAliasCycles.self)

    private typealias ComputeTypeAliasCycles = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    static func typeAliasCycles(in graph: [[Int]]) -> [Int]? {
        guard !graph.isEmpty else { return [] }
        guard let typeAliasCycles = typeAliasCyclesEntry else { return nil }
        var input: [UInt64] = [UInt64(graph.count)]
        for refs in graph {
            input.append(UInt64(refs.count))
            input.append(contentsOf: refs.map(UInt64.init))
        }
        var output = Array(repeating: UInt64.max, count: graph.count)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                typeAliasCycles(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count <= UInt64(output.count) else { return nil }
        let indices = output.prefix(Int(count))
        guard indices.allSatisfy({ $0 < UInt64(graph.count) }) else { return nil }
        return indices.map(Int.init)
    }
}
