import Testing
@testable import CompilerCore

@Suite("KType enclosing argument order planner")
struct KTypeEnclosingArgumentOrderPlannerTests {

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
