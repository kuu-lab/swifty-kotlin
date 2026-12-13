import Testing
@testable import CompilerCore

@Suite("KType enclosing argument order planner")
struct KTypeEnclosingArgumentOrderPlannerTests {
    /// Reimplementation of the pre-Lean slicing loop over storage positions.
    /// Kept in sync with the algorithm documented in
    /// `ParserProofs/KTypeEnclosingArgumentOrder.lean`.
    private static func legacyOrder(ownerArities: [Int], enclosingArgumentCount: Int) -> [Int] {
        var remainingCount = enclosingArgumentCount
        var result: [Int] = []
        for arity in ownerArities {
            guard arity > 0, arity <= remainingCount else { continue }
            let start = remainingCount - arity
            result.append(contentsOf: Array(start ..< remainingCount))
            remainingCount = start
        }
        if remainingCount > 0 {
            result.append(contentsOf: Array(0 ..< remainingCount))
        }
        return result
    }

    private static func arityLists(maxLength: Int, maxArity: Int) -> [[Int]] {
        var result: [[Int]] = []
        for length in 0 ... maxLength {
            var lists: [[Int]] = [[]]
            for _ in 0 ..< length {
                lists = lists.flatMap { prefix in (0 ... maxArity).map { prefix + [$0] } }
            }
            result.append(contentsOf: lists)
        }
        return result
    }

    @Test("Lean plan matches the legacy slicing loop exhaustively over small shapes")
    func exhaustiveParityWithLegacy() throws {
        for arities in Self.arityLists(maxLength: 4, maxArity: 4) {
            for total in 0 ... 8 {
                let lean = try #require(
                    LeanKTypeEnclosingArgumentOrderPlanner.reflectionOrder(
                        ownerArities: arities, enclosingArgumentCount: total
                    ),
                    "arities \(arities) total \(total)"
                )
                #expect(
                    lean == Self.legacyOrder(ownerArities: arities, enclosingArgumentCount: total),
                    "arities \(arities) total \(total)"
                )
            }
        }
    }

    @Test("Unattributed leading elements keep storage order and go last")
    func remainderGoesLast() throws {
        #expect(LeanKTypeEnclosingArgumentOrderPlanner.reflectionOrder(
            ownerArities: [1], enclosingArgumentCount: 3
        ) == [2, 0, 1])
        // The remainder case can far exceed the input word count, which the
        // capacity boost must cover.
        #expect(LeanKTypeEnclosingArgumentOrderPlanner.reflectionOrder(
            ownerArities: [0], enclosingArgumentCount: 100
        ) == Array(0 ..< 100))
    }

    @Test("Generated scan resolves the order through the typed dispatch")
    func directGeneratedScan() {
        let result = LeanParser.runScan(KTypeEnclosingArgumentOrderInput(
            ownerArities: [2, 1], enclosingArgumentCount: 3
        ))
        #expect(result != nil)
        #expect(result?.order == [1, 2, 0])
    }
}
