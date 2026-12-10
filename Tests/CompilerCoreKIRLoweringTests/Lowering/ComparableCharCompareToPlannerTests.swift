import Testing
@testable import CompilerCore

@Suite("Comparable Char compareTo lowering planner")
struct ComparableCharCompareToPlannerTests {
    private typealias Planner = LeanComparableCharCompareToPlanner

    private func fallback(_ input: Planner.Input) -> Planner.Decision {
        let receiverEligible = switch input.receiverShape {
        case .other:
            false
        case .directName, .nullAssertedName:
            input.receiverNonEscaping
        }
        let eligible = input.singleArgument
            && input.compareToName
            && input.knownComparableCallee
            && receiverEligible
        let route: Planner.Route = if !eligible {
            .fallback
        } else if input.safeCall {
            .nullMergedPrimitiveCompare
        } else {
            .directPrimitiveCompare
        }
        return Planner.Decision(
            route: route,
            unwrapsReceiver: route == .nullMergedPrimitiveCompare && input.receiverNullable,
            usesNullableResult: route == .nullMergedPrimitiveCompare,
            defersArgumentEvaluation: route == .nullMergedPrimitiveCompare
        )
    }

    @Test("Authoritative decision matches fallback on every input combination")
    func parityWithFallback() {
        for shape in [Planner.ReceiverShape.other, .directName, .nullAssertedName] {
            for singleArgument in [false, true] {
                for compareToName in [false, true] {
                    for knownComparableCallee in [false, true] {
                        for receiverNonEscaping in [false, true] {
                            for safeCall in [false, true] {
                                for receiverNullable in [false, true] {
                                    let input = Planner.Input(
                                        singleArgument: singleArgument,
                                        compareToName: compareToName,
                                        knownComparableCallee: knownComparableCallee,
                                        receiverShape: shape,
                                        receiverNonEscaping: receiverNonEscaping,
                                        safeCall: safeCall,
                                        receiverNullable: receiverNullable
                                    )
                                    #expect(
                                        Planner.decision(input) == fallback(input),
                                        "\(input)"
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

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
