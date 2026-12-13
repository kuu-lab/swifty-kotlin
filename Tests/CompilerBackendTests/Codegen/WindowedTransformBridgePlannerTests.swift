@testable import CompilerCore
import Testing

@Suite
struct WindowedTransformBridgePlannerTests {
    @Test
    func choosesTheRightmostCallableAndPreservesExplicitArguments() {
        #expect(LeanWindowedTransformBridgePlanner.decision(
            callableFlags: [false, true, false, true, false]
        ) == .accepted(.init(
            callableIndex: 3,
            stepArgumentIndex: 1,
            partialWindowsArgumentIndex: 2,
            closureArgumentIndex: 4
        )))
    }

    @Test
    func defaultsOmittedStepAndPartialWindowsWithoutAClosureArgument() {
        #expect(LeanWindowedTransformBridgePlanner.decision(
            callableFlags: [false, true]
        ) == .accepted(.init(
            callableIndex: 1,
            stepArgumentIndex: nil,
            partialWindowsArgumentIndex: nil,
            closureArgumentIndex: nil
        )))
    }

    @Test
    func keepsExplicitStepAndDefaultsPartialWindows() {
        #expect(LeanWindowedTransformBridgePlanner.decision(
            callableFlags: [false, false, true]
        ) == .accepted(.init(
            callableIndex: 2,
            stepArgumentIndex: 1,
            partialWindowsArgumentIndex: nil,
            closureArgumentIndex: nil
        )))
    }

    @Test(arguments: [
        [false, false],
        [true, false],
        [false, false, false, false, true],
    ])
    func rejectsCallsWithoutASupportedCallablePosition(_ callableFlags: [Bool]) {
        #expect(LeanWindowedTransformBridgePlanner.decision(callableFlags: callableFlags) == .rejected)
    }
}
