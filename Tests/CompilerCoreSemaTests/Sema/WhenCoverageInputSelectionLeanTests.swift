#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct WhenCoverageInputSelectionLeanTests {
    @Test func testLeanSelectionMatchesCoverageRecordingRules() {
        for kind in WhenCoverageInputKind.allCases {
            for valueIsTrue in [false, true] {
                for conditionTypeIsBoolean in [false, true] {
                    for checksSubject in [false, true] {
                        for hasTargetType in [false, true] {
                            for isNegated in [false, true] {
                                for isGuarded in [false, true] {
                                    let actual = LeanParser.whenCoverageInputActions(
                                        kind: kind,
                                        valueIsTrue: valueIsTrue,
                                        conditionTypeIsBoolean: conditionTypeIsBoolean,
                                        checksSubject: checksSubject,
                                        hasTargetType: hasTargetType,
                                        isNegated: isNegated,
                                        isGuarded: isGuarded
                                    )
                                    #expect(actual == expectedActions(
                                        kind: kind,
                                        valueIsTrue: valueIsTrue,
                                        conditionTypeIsBoolean: conditionTypeIsBoolean,
                                        checksSubject: checksSubject,
                                        hasTargetType: hasTargetType,
                                        isNegated: isNegated,
                                        isGuarded: isGuarded
                                    ))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func expectedActions(
        kind: WhenCoverageInputKind,
        valueIsTrue: Bool,
        conditionTypeIsBoolean: Bool,
        checksSubject: Bool,
        hasTargetType: Bool,
        isNegated: Bool,
        isGuarded: Bool
    ) -> WhenCoverageInputActions {
        guard !isGuarded else { return [] }
        switch kind {
        case .booleanLiteral:
            var actions: WhenCoverageInputActions = [.symbolName]
            if conditionTypeIsBoolean {
                actions.insert(valueIsTrue ? .trueCase : .falseCase)
            }
            return actions
        case .nullLiteral:
            return [.nullCase]
        case .nameReference, .zeroArgumentMemberCall:
            return [.symbolName]
        case .isCheck:
            guard checksSubject, hasTargetType else { return [] }
            return isNegated ? [.negatedTypeCheck] : [.positiveTypeCheck]
        case .other:
            return []
        }
    }
}
#endif
