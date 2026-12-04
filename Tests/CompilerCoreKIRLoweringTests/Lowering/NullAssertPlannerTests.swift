import Testing

@testable import CompilerCore

@Suite("Null assert planner")
struct NullAssertPlannerTests {
    @Test("Lean decision matches legacy fallback for every input combination")
    func leanDecisionMatchesLegacyFallbackForEveryInputCombination() {
        for probeCannotBeNull in [false, true] {
            for hasMessage in [false, true] {
                for hasPrimitiveUnbox in [false, true] {
                    for hasValueClassUnbox in [false, true] {
                        let input = LeanNullAssertPlanner.Input(
                            probeCannotBeNull: probeCannotBeNull,
                            hasMessage: hasMessage,
                            hasPrimitiveUnbox: hasPrimitiveUnbox,
                            hasValueClassUnbox: hasValueClassUnbox
                        )
                        #expect(LeanNullAssertPlanner.decision(input) == LeanNullAssertPlanner.fallbackDecision(input))
                    }
                }
            }
        }
    }

    @Test("non-nullable operand skips the throwing probe")
    func nonNullableOperandSkipsProbe() {
        let input = LeanNullAssertPlanner.Input(
            probeCannotBeNull: true, hasMessage: true, hasPrimitiveUnbox: false, hasValueClassUnbox: false
        )
        #expect(LeanNullAssertPlanner.authoritativeDecision(input).probeRoute == .skipProbe)
    }

    @Test("nullable operand always routes through a throwing probe")
    func nullableOperandEmitsThrowingProbe() {
        for hasMessage in [false, true] {
            let input = LeanNullAssertPlanner.Input(
                probeCannotBeNull: false, hasMessage: hasMessage, hasPrimitiveUnbox: false, hasValueClassUnbox: false
            )
            let route = LeanNullAssertPlanner.authoritativeDecision(input).probeRoute
            #expect(route == .notnull || route == .notnullMsg)
            #expect((route == .notnullMsg) == hasMessage)
        }
    }

    @Test("primitive unbox wins over value class unbox and copy")
    func primitiveUnboxWins() {
        let input = LeanNullAssertPlanner.Input(
            probeCannotBeNull: false, hasMessage: false, hasPrimitiveUnbox: true, hasValueClassUnbox: true
        )
        #expect(LeanNullAssertPlanner.authoritativeDecision(input).resultRoute == .primitiveUnbox)
    }

    @Test("plain copy when no unbox applies")
    func plainCopyWithoutUnboxes() {
        let input = LeanNullAssertPlanner.Input(
            probeCannotBeNull: false, hasMessage: false, hasPrimitiveUnbox: false, hasValueClassUnbox: false
        )
        #expect(LeanNullAssertPlanner.authoritativeDecision(input).resultRoute == .copyOperand)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = NullAssertPlanScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(NullAssertPlanScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = NullAssertPlanScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(NullAssertPlanInput(probeCannotBeNull: 0, hasMessage: 1, hasPrimitiveUnbox: 0, hasValueClassUnbox: 0))?.probeRoute == 2)
    }

}

private extension LeanNullAssertPlanner {
    static func fallbackDecision(_ input: Input) -> Decision {
        let probe: ProbeRoute = input.probeCannotBeNull
            ? .skipProbe
            : (input.hasMessage ? .notnullMsg : .notnull)
        let result: ResultRoute = input.hasPrimitiveUnbox
            ? .primitiveUnbox
            : (input.hasValueClassUnbox ? .valueClassUnbox : .copyOperand)
        return Decision(probeRoute: probe, resultRoute: result)
    }
}
