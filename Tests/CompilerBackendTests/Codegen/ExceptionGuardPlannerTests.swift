import Testing
@testable import CompilerCore

@Suite("Exception guard planner")
struct ExceptionGuardPlannerTests {
    typealias Handler = (start: Int?, end: Int?, handler: Int?)

    private func entries(of plan: LeanExceptionGuardPlanner.Plan) -> [[Int]]? {
        guard case let .entries(entries) = plan else { return nil }
        return entries.map { [$0.start, $0.end, $0.handler, $0.sourceIndex] }
    }

    @Test("Empty ranges are dropped and non-empty keep priority order")
    func emptyRangesDropped() {
        let handlers: [Handler] = [
            (0, 5, 20),
            (8, 8, 24),
            (5, 9, 28),
            (9, 9, 32),
            (9, 12, 36),
        ]
        guard case let .entries(entries) = LeanExceptionGuardPlanner.planTable(handlers) else {
            Issue.record("expected entries")
            return
        }
        #expect(entries.map { [$0.start, $0.end, $0.handler, $0.sourceIndex] } == [
            [0, 5, 20, 0], [5, 9, 28, 2], [9, 12, 36, 4],
        ])
    }

    @Test("Missing labels and inverted ranges are unresolvable, not dropped")
    func unresolvableCases() {
        for handlers in [
            [(start: nil, end: 5, handler: 20)],
            [(start: 0, end: nil, handler: 20)],
            [(start: 0, end: 5, handler: nil)],
            [(start: 6, end: 5, handler: 20)],
            [(start: 0, end: 5, handler: 20), (start: 9, end: 4, handler: 20)],
        ] as [[Handler]] {
            guard case .unresolvable = LeanExceptionGuardPlanner.planTable(handlers) else {
                Issue.record("expected unresolvable for \(handlers)")
                return
            }
        }
    }
    @Test("Generated scan resolves variable-length output through the typed dispatch")
    func directGeneratedScan() {
        // one handler start 0 end 5 handler 7 type 0 -> one entry, output [0, 1, 0, 5, 7, 0]
        let input = ExceptionGuardInput(words: [1, 1, 0, 1, 5, 1, 7, 0])
        let result = LeanParser.runScan(input)
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.output == [0, 1, 0, 5, 7, 0])
    }

}
