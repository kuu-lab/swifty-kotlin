#if canImport(Testing)
import Testing
@testable import CompilerCore

@Suite("Inline lambda capture planner")
struct InlineLambdaCapturePlannerTests {
    @Test
    func captureSourceAndPackingDecisionUseLeanRules() {
        let counts = [0, 1, 2, 65_536]
        for expressionMapPresent in [false, true] {
            for expressionCount in counts {
                for symbolMapPresent in [false, true] {
                    for symbolCount in counts {
                        for hasClosureParameter in [false, true] {
                            let decision = LeanInlineLambdaCapturePlanner.authoritativeDecision(
                                expressionCaptureCount: expressionMapPresent ? expressionCount : nil,
                                symbolCaptureCount: symbolMapPresent ? symbolCount : nil,
                                hasClosureParameter: hasClosureParameter
                            )
                            let expectedSource: LeanInlineLambdaCapturePlanner.CaptureSource = if expressionMapPresent {
                                .expression
                            } else if symbolMapPresent {
                                .symbol
                            } else {
                                .none
                            }
                            let expectedCount = expressionMapPresent ? expressionCount : (symbolMapPresent ? symbolCount : 0)
                            #expect(decision.captureSource == expectedSource)
                            #expect(decision.captureCount == expectedCount)
                            #expect(decision.packsEnvironment == (hasClosureParameter && expectedCount >= 2))
                        }
                    }
                }
            }
        }
    }
}
#endif
