import RuntimeABI
import Testing

@Suite
struct RuntimeCoroutineExportEffectTests {
    @Test(arguments: ["__kk_dispatcher_immediate_or_self", "kk_channel_is_closed_token"])
    func receiverOrStatusWordOperationsHaveNoThrowChannel(name: String) throws {
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(!spec.isThrowing)
        #expect(spec.parameters.map(\.type) == [.intptr])
        #expect(spec.returnType == .intptr)
    }
}

import RuntimeABI
import Testing

@Suite
struct RuntimeCoroutineInternalEffectTests {
    @Test(arguments: ["__kk_flow_stopped", "kk_is_cancellation_exception"])
    func runtimeSentinelAndTypeQueryNeverThrow(name: String) throws {
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(!spec.isThrowing)
        #expect(spec.parameters.map(\.type) == (name == "__kk_flow_stopped" ? [] : [.intptr]))
        #expect(spec.returnType == .intptr)
    }
}
