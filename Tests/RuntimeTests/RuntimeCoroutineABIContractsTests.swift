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

import Testing
@testable import Runtime

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeTestSchedulerABITests {
    @Test
    func clockBridgesUseWordSizedABIWithoutTruncatingLongValues() {
        let advanceTime: (Int, Int) -> Int = kk_test_scheduler_advance_time_by
        let schedulerTime: (Int) -> Int = kk_test_scheduler_current_time
        let scopeTime: (Int) -> Int = kk_test_scope_current_time
        let scope = kk_coroutine_scope_new()
        defer { #expect(kk_coroutine_scope_wait(scope) == runtimeNullSentinelInt) }
        let scheduler = kk_test_scope_scheduler(scope)

        #expect(schedulerTime(scheduler) == 0)
        #expect(scopeTime(scope) == 0)
        _ = advanceTime(scheduler, 3_000_000_000)
        #expect(schedulerTime(scheduler) == 3_000_000_000)
        #expect(scopeTime(scope) == 3_000_000_000)
    }
}
