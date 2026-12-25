@testable import CompilerCore
import RuntimeABI
import Testing

@Suite
struct RuntimeThrownChannelQueryTests {
    @Test
    func resultFamilyUsesRegisteredThrownChannelWithoutChangingCapturePolicy() {
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        let lowerer = driver.callLowerer
        let interner = StringInterner()
        // Catching operations retain their local exception-capture policy even
        // though the underlying runtime signature has an exception channel.
        let captureLocally: Set<String> = [
            "kk_runtime_result_run_catching", "kk_runtime_result_recover_catching",
        ]
        for spec in RuntimeABISpec.resultFunctions {
            let callee = interner.intern(spec.name)
            let expected = spec.isThrowing && spec.parameters.last?.isThrownResult == true
            #expect(lowerer.needsThrownChannel(calleeName: callee, interner: interner) == expected)
            #expect(lowerer.shouldRethrowThrownChannelResult(calleeName: callee, interner: interner)
                == (expected && !captureLocally.contains(spec.name)))
        }
    }

    @Test
    func nonChannelEffectsAreNotExplicitThrownRoutes() {
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        let lowerer = driver.callLowerer
        let interner = StringInterner()
        let effectsWithoutChannel = RuntimeABISpec.allFunctions.filter {
            $0.isThrowing && $0.parameters.last?.isThrownResult != true
        }
        #expect(!effectsWithoutChannel.isEmpty)
        for spec in effectsWithoutChannel {
            let callee = interner.intern(spec.name)
            #expect(!lowerer.needsThrownChannel(calleeName: callee, interner: interner))
            #expect(!lowerer.shouldRethrowThrownChannelResult(calleeName: callee, interner: interner))
        }
    }
}
