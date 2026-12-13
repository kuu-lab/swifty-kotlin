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

    @Test("Missing generated symbol leaves the scalar wrapper unavailable")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = ComparableCharCompareToScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(ComparableCharCompareToScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = ComparableCharCompareToScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        let input = ComparableCharCompareToInput(
            singleArgument: 1,
            compareToName: 1,
            knownComparableCallee: 1,
            receiverShape: 2,
            receiverNonEscaping: 1,
            safeCall: 1,
            receiverNullable: 1
        )
        #expect(scalar?.call(input)?.route == 2)
        #expect(scalar?.call(input)?.unwrapReceiver == 1)
        let fallbackInput = ComparableCharCompareToInput(
            singleArgument: 1,
            compareToName: 1,
            knownComparableCallee: 0,
            receiverShape: 2,
            receiverNonEscaping: 1,
            safeCall: 1,
            receiverNullable: 1
        )
        #expect(scalar?.call(fallbackInput)?.route == 0)
    }
}
