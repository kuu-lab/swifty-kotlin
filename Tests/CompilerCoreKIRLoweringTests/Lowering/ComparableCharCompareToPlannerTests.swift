import Testing
@testable import CompilerCore

@Suite("Comparable Char compareTo lowering planner")
struct ComparableCharCompareToPlannerTests {
    private typealias Planner = LeanComparableCharCompareToPlanner

    @Test("Each route and control bit decodes from the Lean decision")
    func routesAndControlsDecode() {
        var input = Planner.Input(
            singleArgument: true,
            compareToName: true,
            knownComparableCallee: true,
            receiverShape: .nullAssertedName,
            receiverNonEscaping: true,
            safeCall: true,
            receiverNullable: true
        )
        #expect(Planner.authoritativeDecision(input) == .init(
            route: .nullMergedPrimitiveCompare,
            unwrapsReceiver: true,
            usesNullableResult: true,
            defersArgumentEvaluation: true
        ))

        input.receiverShape = .directName
        input.safeCall = false
        #expect(Planner.authoritativeDecision(input) == .init(
            route: .directPrimitiveCompare,
            unwrapsReceiver: false,
            usesNullableResult: false,
            defersArgumentEvaluation: false
        ))

        input.receiverNonEscaping = false
        #expect(Planner.authoritativeDecision(input).route == .fallback)
    }

}
