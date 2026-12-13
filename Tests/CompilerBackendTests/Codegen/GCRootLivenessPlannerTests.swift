import CompilerCore
import Testing

@Suite
struct GCRootLivenessPlannerTests {
    @Test(arguments: [1, 63, 64, 65, 129])
    func blockRowsMatchInstructionLiveness(rootCount: Int) throws {
        let edges = [[1, 2], [2], [1, 3], [], [4]]
        let instructionEdges = [[1], [2, 4], [3], [4], [5], [2, 6], [], [7]]
        let starts = [0, 2, 4, 6, 7]
        let ends = [1, 3, 5, 6, 7]
        let uses = [[0, 64], [1], [63], [0, 128], [64], [1, 128], [128], [63, 64]]
            .map { $0.filter { $0 < rootCount } }
        let defs = [[0], [64], [128], [63], [1], [0], [], [63]]
            .map { $0.filter { $0 < rootCount } }
        let reference = try #require(LeanCoroutineLivenessPlanner.solve(
            successors: instructionEdges, uses: uses, defs: defs, variableCount: rootCount
        ))
        let packed = try #require(LeanGCRootLivenessPlanner.packedRows(
            rootCount: rootCount, blockStarts: starts, successors: edges, uses: uses, defs: defs
        ))
        let words = (rootCount + 63) / 64
        var expected = [UInt64](repeating: 0, count: starts.count * words * 2)
        for block in starts.indices {
            for bit in reference.liveIn[starts[block]] {
                expected[block * words + bit / 64] |= 1 << (bit % 64)
            }
            for bit in reference.liveOut[ends[block]] {
                expected[(starts.count + block) * words + bit / 64] |= 1 << (bit % 64)
            }
        }
        #expect(packed == expected)
    }
}
