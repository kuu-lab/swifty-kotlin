package enum LeanGCRootLivenessPlanner {
    private static let solve = LeanParser.featureSymbol("kswiftk_lean_parser_gc_root_liveness", as: LeanParser.WordPlan.self)

    package static func packedRows(
        rootCount: Int, blockStarts: [Int], successors: [[Int]], uses: [[Int]], defs: [[Int]]
    ) -> [UInt64]? {
        guard let solve, rootCount > 0, rootCount <= Int.max - 63, blockStarts.first == 0,
              blockStarts.count == successors.count, uses.count == defs.count else { return nil }
        let wordsPerBlock = (rootCount + 63) / 64
        guard blockStarts.count <= Int.max / 2 / wordsPerBlock else { return nil }
        var input = [UInt64(blockStarts.count), UInt64(rootCount)]
        for (block, start) in blockStarts.enumerated() {
            let end = block + 1 < blockStarts.count ? blockStarts[block + 1] : uses.count
            guard start < end, end <= uses.count else { return nil }
            input.append(UInt64(successors[block].count))
            for successor in successors[block] {
                guard blockStarts.indices.contains(successor) else { return nil }
                input.append(UInt64(successor))
            }
            let eventCountIndex = input.count
            input.append(0)
            for instruction in start ..< end {
                for bit in uses[instruction] {
                    guard (0 ..< rootCount).contains(bit) else { return nil }
                    input.append(UInt64(bit) << 1)
                }
                for bit in defs[instruction] {
                    guard (0 ..< rootCount).contains(bit) else { return nil }
                    input.append((UInt64(bit) << 1) | 1)
                }
            }
            input[eventCountIndex] = UInt64(input.count - eventCountIndex - 1)
        }
        var output = [UInt64](repeating: 0, count: blockStarts.count * wordsPerBlock * 2)
        let count = input.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { output in
                solve(input.baseAddress!, input.count, output.baseAddress!, output.count)
            }
        }
        return count == UInt64(output.count) ? output : nil
    }
}
