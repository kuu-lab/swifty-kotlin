import Testing
@testable import CompilerCore

@Suite("Comparable Char compareTo lowering planner")
struct ComparableCharCompareToPlannerTests {
    private typealias Planner = LeanComparableCharCompareToPlanner

    @Test("Safe rewrites merge null and defer argument evaluation")
    func safeRewriteControls() {
        let input = Planner.Input(
            singleArgument: true,
            compareToName: true,
            knownComparableCallee: true,
            receiverShape: .nullAssertedName,
            receiverNonEscaping: true,
            safeCall: true,
            receiverNullable: true
        )
        let decision = Planner.authoritativeDecision(input)
        #expect(decision.route == .nullMergedPrimitiveCompare)
        #expect(decision.unwrapsReceiver)
        #expect(decision.usesNullableResult)
        #expect(decision.defersArgumentEvaluation)
    }

    @Test("Normal rewrites and fallback keep nullable controls disabled")
    func directAndFallbackControls() {
        var input = Planner.Input(
            singleArgument: true,
            compareToName: true,
            knownComparableCallee: true,
            receiverShape: .directName,
            receiverNonEscaping: true,
            safeCall: false,
            receiverNullable: true
        )
        let direct = Planner.authoritativeDecision(input)
        #expect(direct.route == .directPrimitiveCompare)
        #expect(!direct.unwrapsReceiver)
        #expect(!direct.usesNullableResult)
        #expect(!direct.defersArgumentEvaluation)

        input.receiverNonEscaping = false
        let fallbackDecision = Planner.authoritativeDecision(input)
        #expect(fallbackDecision.route == .fallback)
        #expect(!fallbackDecision.unwrapsReceiver)
        #expect(!fallbackDecision.usesNullableResult)
        #expect(!fallbackDecision.defersArgumentEvaluation)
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
