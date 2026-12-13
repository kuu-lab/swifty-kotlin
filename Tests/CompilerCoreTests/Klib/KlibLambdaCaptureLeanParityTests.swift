@testable import CompilerCore
import Testing

@Suite
struct KlibLambdaCaptureLeanParityTests {
    private func input(
        root: UInt64,
        nodeCount: UInt64,
        edges: [(UInt64, UInt64)],
        references: [(UInt64, UInt64)],
        available: [UInt64]
    ) -> [UInt64] {
        var words = [1, root, nodeCount, UInt64(edges.count), UInt64(references.count), UInt64(available.count)]
        for edge in edges { words.append(contentsOf: [edge.0, edge.1]) }
        for reference in references { words.append(contentsOf: [reference.0, reference.1]) }
        words.append(contentsOf: available)
        return words
    }

    @Test
    func rejectsNonCanonicalOrOutOfRangeInput() {
        let valid = input(
            root: 0,
            nodeCount: 3,
            edges: [(0, 1)],
            references: [(1, 2)],
            available: [2]
        )
        #expect(LeanParser.klibLambdaCaptures(valid, outputCapacity: 1) == [2])

        var unsorted = valid
        unsorted[unsorted.count - 1] = 1
        unsorted.append(1)
        unsorted[5] = 2
        #expect(LeanParser.klibLambdaCaptures(unsorted, outputCapacity: 2) == nil)

        var duplicateEdge = valid
        duplicateEdge[3] = 2
        duplicateEdge.insert(contentsOf: [0, 1], at: 8)
        #expect(LeanParser.klibLambdaCaptures(duplicateEdge, outputCapacity: 1) == nil)

        var outOfRange = valid
        outOfRange[7] = 2
        #expect(LeanParser.klibLambdaCaptures(outOfRange, outputCapacity: 1) == nil)
    }
}
