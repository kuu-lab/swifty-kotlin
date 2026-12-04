@testable import CompilerCore
import Foundation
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

    private func expected(
        root: UInt64,
        edges: [(UInt64, UInt64)],
        references: [(UInt64, UInt64)],
        available: [UInt64]
    ) -> [Int] {
        var reachable: Set<UInt64> = [root]
        var pending = [root]
        while let body = pending.popLast() {
            for edge in edges where edge.0 == body && !reachable.contains(edge.1) {
                reachable.insert(edge.1)
                pending.append(edge.1)
            }
        }
        let referenced = Set(references.filter { reachable.contains($0.0) }.map { $0.1 })
        return available.filter { referenced.contains($0) }.map { Int($0) }
    }

    private func compare(
        root: UInt64,
        nodeCount: UInt64,
        edges: [(UInt64, UInt64)],
        references: [(UInt64, UInt64)],
        available: [UInt64],
        _ sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) {
        let result = LeanParser.klibLambdaCaptures(
            input(root: root, nodeCount: nodeCount, edges: edges, references: references, available: available),
            outputCapacity: available.count
        )
        #expect(result == expected(root: root, edges: edges, references: references, available: available), sourceLocation: sourceLocation)
    }

    @Test
    func matchesTransitiveReachabilityAndAvailableIntersection() {
        compare(
            root: 0,
            nodeCount: 5,
            edges: [(0, 1), (1, 2)],
            references: [(0, 5), (1, 3), (2, 8), (3, 2)],
            available: [2, 3, 5, 8]
        )
    }

    @Test
    func cyclesAndSharedBodiesAreStable() {
        compare(
            root: 0,
            nodeCount: 6,
            edges: [(0, 1), (0, 2), (1, 0), (2, 1)],
            references: [(0, 1), (1, 7), (2, 4), (4, 9)],
            available: [1, 4, 7, 9]
        )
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
