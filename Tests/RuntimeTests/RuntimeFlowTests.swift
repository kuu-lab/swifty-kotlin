import Foundation
import RuntimeABI
@testable import Runtime
import Testing

private typealias RuntimeFlowEmitterEntry = @convention(c) (UnsafeMutablePointer<Int>?) -> Int
private typealias RuntimeCapturingFlowEmitterEntry = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
/// Non-suspend collector ABI: (closureRaw, value, outThrown)
private typealias RuntimeFlowCollectorEntry = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int
/// Suspend collector ABI: (closureRaw, value, continuation, outThrown)
private typealias RuntimeFlowSuspendCollectorEntry = @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int
/// Map/filter ABI: (closureRaw, elem, outThrown)
private typealias RuntimeFlowUnaryEntry = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int


@_cdecl("runtime_test_capturing_flow_emitter")
private func runtime_test_capturing_flow_emitter(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let value = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    _ = kk_flow_emit(0, value, 0, outThrown)
    return kk_coroutine_state_exit(continuation, 0)
}

private enum RuntimeFlowTag: Int {
    case emit = 0
    case map = 1
    case filter = 2
    case take = 3
    case onEach = 4
    case distinctUntilChanged = 5
    case catchHandler = 6
    case retry = 7
    case retryWhen = 8
    case buffer = 14
    case conflate = 15
    case debounce = 17
    case sample = 18
}

private final class RuntimeFlowTestState: @unchecked Sendable {
    private let lock = NSLock()
    private var collectedValues: [Int] = []
    private var mapCallCount = 0
    private var filterCallCount = 0
    private var collectorCallCount = 0
    private var emitCallCount = 0

    func reset() {
        lock.lock()
        collectedValues.removeAll(keepingCapacity: true)
        mapCallCount = 0
        filterCallCount = 0
        collectorCallCount = 0
        emitCallCount = 0
        lock.unlock()
    }

    func recordEmitCall() {
        lock.lock()
        emitCallCount += 1
        lock.unlock()
    }

    func recordMapCall() {
        lock.lock()
        mapCallCount += 1
        lock.unlock()
    }

    func recordFilterCall() {
        lock.lock()
        filterCallCount += 1
        lock.unlock()
    }

    @discardableResult
    func recordCollectorValue(_ value: Int) -> Int {
        lock.lock()
        collectorCallCount += 1
        collectedValues.append(value)
        let count = collectorCallCount
        lock.unlock()
        return count
    }

    func snapshot() -> (values: [Int], mapCalls: Int, filterCalls: Int, collectorCalls: Int, emitCalls: Int) {
        lock.lock()
        let snapshot = (values: collectedValues, mapCalls: mapCallCount, filterCalls: filterCallCount, collectorCalls: collectorCallCount, emitCalls: emitCallCount)
        lock.unlock()
        return snapshot
    }
}

private let runtimeFlowTestState = RuntimeFlowTestState()

private final class RuntimeFlowLatestTestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private let delayMillis: Int
    private let throwOnValue: Int?
    private let thrownException: Int
    private let onStart: (@Sendable (Int) -> Void)?
    private var started: [Int] = []
    private var completed: [Int] = []

    init(
        delayMillis: Int,
        throwOnValue: Int? = nil,
        thrownException: Int = 0,
        onStart: (@Sendable (Int) -> Void)? = nil
    ) {
        self.delayMillis = delayMillis
        self.throwOnValue = throwOnValue
        self.thrownException = thrownException
        self.onStart = onStart
    }

    func recordStart(_ value: Int) {
        lock.lock()
        started.append(value)
        lock.unlock()
        onStart?(value)
    }

    func recordCompletion(_ value: Int) {
        lock.lock()
        completed.append(value)
        lock.unlock()
    }

    func snapshot() -> (started: [Int], completed: [Int]) {
        lock.lock()
        defer { lock.unlock() }
        return (started, completed)
    }

    var configuredDelayMillis: Int { delayMillis }
    var valueToThrowOn: Int? { throwOnValue }
    var exception: Int { thrownException }
}

@_cdecl("runtime_test_flow_latest_suspend_collector")
private func runtime_test_flow_latest_suspend_collector(
    _ recorderHandle: Int,
    _ value: Int,
    _ continuation: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    guard let recorderPointer = UnsafeMutableRawPointer(bitPattern: recorderHandle),
          let state = runtimeContinuationState(from: continuation)
    else { return 0 }
    let recorder = Unmanaged<RuntimeFlowLatestTestRecorder>.fromOpaque(recorderPointer).takeUnretainedValue()
    let label = kk_coroutine_state_enter(continuation, 273_701)
    if label == 0 {
        recorder.recordStart(value)
        if recorder.valueToThrowOn == value {
            outThrown?.pointee = recorder.exception
            return 0
        }
        _ = kk_coroutine_state_set_label(continuation, 1)
        return kk_kxmini_delay(recorder.configuredDelayMillis, continuation)
    }
    if let job = state.jobHandle, job.cancellationSnapshot() {
        outThrown?.pointee = runtimeJobCancellationException(job)
        return 0
    }
    recorder.recordCompletion(value)
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 0)
}

private let runtimeFlowFlatMapLatestEmitterFunctionID = 273_702

@_cdecl("runtime_test_flow_flat_map_latest_inner")
private func runtime_test_flow_flat_map_latest_inner(
    _ continuation: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    let value = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    if kk_coroutine_state_enter(continuation, runtimeFlowFlatMapLatestEmitterFunctionID) == 0 {
        _ = kk_flow_emit(0, value * 10, RuntimeFlowTag.emit.rawValue, outThrown)
        _ = kk_coroutine_state_set_label(continuation, 1)
        return kk_kxmini_delay(80, continuation)
    }
    if let job = runtimeContinuationState(from: continuation)?.jobHandle,
       job.cancellationSnapshot()
    {
        outThrown?.pointee = runtimeJobCancellationException(job)
        return 0
    }
    _ = kk_flow_emit(0, value, RuntimeFlowTag.emit.rawValue, outThrown)
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 0)
}

@_cdecl("runtime_test_flow_flat_map_latest_mapper")
private func runtime_test_flow_flat_map_latest_mapper(
    _: Int,
    _ value: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = 0
    let continuation = kk_coroutine_continuation_new(runtimeFlowFlatMapLatestEmitterFunctionID)
    _ = kk_coroutine_launcher_arg_set(continuation, 0, Int64(value))
    let emitter = unsafeBitCast(
        runtime_test_flow_flat_map_latest_inner as RuntimeCapturingFlowEmitterEntry,
        to: Int.self
    )
    return kk_flow_create(emitter, continuation)
}

private final class RuntimeFlowErrorTestState: @unchecked Sendable {
    private let lock = NSLock()
    private var catchCallCount = 0
    private var retryEmitterInvocationCount = 0
    private var alwaysFailEmitterInvocationCount = 0
    private var retryWhenAttempts: [Int] = []

    func reset() {
        lock.lock()
        catchCallCount = 0
        retryEmitterInvocationCount = 0
        alwaysFailEmitterInvocationCount = 0
        retryWhenAttempts.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    func recordCatchCall() {
        lock.lock()
        catchCallCount += 1
        lock.unlock()
    }

    func recordRetryEmitterInvocation() -> Int {
        lock.lock()
        retryEmitterInvocationCount += 1
        let value = retryEmitterInvocationCount
        lock.unlock()
        return value
    }

    func recordAlwaysFailEmitterInvocation() -> Int {
        lock.lock()
        alwaysFailEmitterInvocationCount += 1
        let value = alwaysFailEmitterInvocationCount
        lock.unlock()
        return value
    }

    func recordRetryWhenAttempt(_ attempt: Int) {
        lock.lock()
        retryWhenAttempts.append(attempt)
        lock.unlock()
    }

    func snapshot() -> (catchCalls: Int, retryEmitterInvocations: Int, alwaysFailEmitterInvocations: Int, retryWhenAttempts: [Int]) {
        lock.lock()
        let snapshot = (
            catchCalls: catchCallCount,
            retryEmitterInvocations: retryEmitterInvocationCount,
            alwaysFailEmitterInvocations: alwaysFailEmitterInvocationCount,
            retryWhenAttempts: retryWhenAttempts
        )
        lock.unlock()
        return snapshot
    }
}

private let runtimeFlowErrorTestState = RuntimeFlowErrorTestState()

@_cdecl("runtime_test_flow_emitter_values_1_2_3_4")
func runtime_test_flow_emitter_values_1_2_3_4(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    let sentinel = __kk_flow_stopped()
    for value in 1 ... 4 {
        runtimeFlowTestState.recordEmitCall()
        let result = kk_flow_emit(0, value, RuntimeFlowTag.emit.rawValue)
        if result == sentinel { break }
    }
    return 0
}

/// Emits a fixed sequence of values captured in the emitter continuation's
/// launcher slots (slot 0 = count, slots 1... = values). KSP-674: replaces the
/// removed `kk_flow_of` bridge for runtime tests that need a cold fixed-value
/// flow, exercising the capturing-emitter ABI of `kk_flow_create`.
@_cdecl("runtime_test_flow_fixed_values_emitter")
func runtime_test_flow_fixed_values_emitter(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    let sentinel = __kk_flow_stopped()
    let count = kk_coroutine_launcher_arg_get(continuation, 0)
    var index: Int64 = 0
    while index < count {
        let value = kk_coroutine_launcher_arg_get(continuation, index + 1)
        let result = kk_flow_emit(0, Int(value), RuntimeFlowTag.emit.rawValue)
        if result == sentinel { break }
        index += 1
    }
    return 0
}

@_cdecl("runtime_test_flow_completing_captured_emitter")
func runtime_test_flow_completing_captured_emitter(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    _ = runtime_test_flow_fixed_values_emitter(continuation, outThrown)
    return kk_coroutine_state_exit(continuation, 0)
}

@_cdecl("runtime_test_flow_throwing_captured_emitter")
func runtime_test_flow_throwing_captured_emitter(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    _ = runtime_test_flow_completing_captured_emitter(continuation, outThrown)
    outThrown?.pointee = 42
    return 0
}

@_cdecl("runtime_test_flow_capturing_cold_emitter")
func runtime_test_flow_capturing_cold_emitter(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    let label = kk_coroutine_state_enter(continuation, 101)
    let value = kk_coroutine_launcher_arg_get(continuation, 0)
    _ = kk_flow_emit(0, label == 0 ? Int(value) : -1, RuntimeFlowTag.emit.rawValue)
    _ = kk_coroutine_state_set_label(continuation, 1)
    return kk_coroutine_state_exit(continuation, 0)
}

private let runtimeFlowSuspendingEmitterFunctionID = 9301

/// State-machine body of a non-capturing `flow { }` emitter that suspends
/// between emits (delay + resume label), matching the compiled builder shape.
@_cdecl("runtime_test_flow_suspending_emitter_body")
func runtime_test_flow_suspending_emitter_body(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    if kk_coroutine_state_enter(continuation, runtimeFlowSuspendingEmitterFunctionID) == 0 {
        _ = kk_flow_emit(0, 1, RuntimeFlowTag.emit.rawValue)
        _ = kk_coroutine_state_set_label(continuation, 1)
        return kk_kxmini_delay(1, continuation)
    }
    _ = kk_flow_emit(0, 2, RuntimeFlowTag.emit.rawValue)
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 0)
}

/// Mirrors the compiler-emitted suspend wrapper for a non-capturing builder:
/// a fresh continuation plus `kk_coroutine_call_suspend_wrapper`, which relays
/// to the ambient continuation whenever one is installed.
@_cdecl("runtime_test_flow_suspending_emitter_wrapper")
func runtime_test_flow_suspending_emitter_wrapper(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let bodyRaw = unsafeBitCast(
        runtime_test_flow_suspending_emitter_body as RuntimeCapturingFlowEmitterEntry,
        to: Int.self
    )
    let continuation = kk_coroutine_continuation_new(runtimeFlowSuspendingEmitterFunctionID)
    return kk_coroutine_call_suspend_wrapper(bodyRaw, continuation, outThrown)
}

@_cdecl("runtime_test_flow_map_throw_on_two")
func runtime_test_flow_map_throw_on_two(_: Int, _ value: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeFlowTestState.recordMapCall()
    if value == 2 {
        outThrown?.pointee = 1
        return 0
    }
    outThrown?.pointee = 0
    return value
}

@_cdecl("runtime_test_flow_filter_even")
func runtime_test_flow_filter_even(_: Int, _ value: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeFlowTestState.recordFilterCall()
    outThrown?.pointee = 0
    return value % 2 == 0 ? 1 : 0
}

@_cdecl("runtime_test_flow_map_double")
func runtime_test_flow_map_double(_: Int, _ value: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeFlowTestState.recordMapCall()
    outThrown?.pointee = 0
    return value * 2
}

@_cdecl("runtime_test_flow_collect_store")
func runtime_test_flow_collect_store(_: Int, _ value: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    _ = runtimeFlowTestState.recordCollectorValue(value)
    outThrown?.pointee = 0
    return 0
}

@_cdecl("runtime_test_flow_collect_throw_on_first")
func runtime_test_flow_collect_throw_on_first(_: Int, _ value: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let callIndex = runtimeFlowTestState.recordCollectorValue(value)
    if callIndex == 1 {
        outThrown?.pointee = 1
        return 0
    }
    outThrown?.pointee = 0
    return 0
}

@_cdecl("runtime_test_flow_capturing_emitter")
func runtime_test_flow_capturing_emitter(_ continuation: Int) -> Int {
    let value = kk_coroutine_launcher_arg_get(continuation, 0)
    _ = kk_flow_emit(0, Int(value), 0)
    return kk_coroutine_state_exit(continuation, 0)
}

/// Emits 10_000 values (1..10000) to simulate a very large / "infinite-ish" source.
/// Records each emit attempt and respects the stop sentinel so the emitter terminates
/// early when the pipeline signals completion (e.g. take(n) exhaustion).
@_cdecl("runtime_test_flow_emitter_large_source")
func runtime_test_flow_emitter_large_source(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    let sentinel = __kk_flow_stopped()
    for value in 1 ... 10_000 {
        runtimeFlowTestState.recordEmitCall()
        let result = kk_flow_emit(0, value, RuntimeFlowTag.emit.rawValue)
        if result == sentinel { break }
    }
    return 0
}

/// Filter that rejects every element (always returns 0 / false).
@_cdecl("runtime_test_flow_filter_reject_all")
func runtime_test_flow_filter_reject_all(_: Int, _: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeFlowTestState.recordFilterCall()
    outThrown?.pointee = 0
    return 0
}

@_cdecl("runtime_test_flow_emitter_burst_1_2_3")
func runtime_test_flow_emitter_burst_1_2_3(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    for value in 1 ... 3 {
        _ = kk_flow_emit(0, value, RuntimeFlowTag.emit.rawValue)
    }
    return 0
}

@_cdecl("runtime_test_flow_emitter_spaced_1_2_3")
func runtime_test_flow_emitter_spaced_1_2_3(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    let now = DispatchTime.now().uptimeNanoseconds
    _ = __kk_flow_emit_with_timestamp(0, 1, RuntimeFlowTag.emit.rawValue, now)
    _ = __kk_flow_emit_with_timestamp(0, 2, RuntimeFlowTag.emit.rawValue, now + 1_500_000)
    _ = __kk_flow_emit_with_timestamp(0, 3, RuntimeFlowTag.emit.rawValue, now + 3_000_000)
    return 0
}

@_cdecl("runtime_test_flow_catch_record")
func runtime_test_flow_catch_record(_: Int, _: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeFlowErrorTestState.recordCatchCall()
    outThrown?.pointee = 0
    return 0
}

@_cdecl("runtime_test_flow_retry_emitter_fail_once")
func runtime_test_flow_retry_emitter_fail_once(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let invocation = runtimeFlowErrorTestState.recordRetryEmitterInvocation()
    runtimeFlowTestState.recordEmitCall()
    _ = kk_flow_emit(0, 1, RuntimeFlowTag.emit.rawValue)
    if invocation == 1 {
        outThrown?.pointee = 901
        return 0
    }
    runtimeFlowTestState.recordEmitCall()
    _ = kk_flow_emit(0, 2, RuntimeFlowTag.emit.rawValue)
    outThrown?.pointee = 0
    return 0
}

@_cdecl("runtime_test_flow_retry_emitter_always_fail")
func runtime_test_flow_retry_emitter_always_fail(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    _ = runtimeFlowErrorTestState.recordAlwaysFailEmitterInvocation()
    runtimeFlowTestState.recordEmitCall()
    _ = kk_flow_emit(0, 7, RuntimeFlowTag.emit.rawValue)
    outThrown?.pointee = 902
    return 0
}

@_cdecl("runtime_test_flow_retry_when_allow_once")
func runtime_test_flow_retry_when_allow_once(_: Int, _ failure: Int, _ attempt: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    _ = failure
    runtimeFlowErrorTestState.recordRetryWhenAttempt(attempt)
    outThrown?.pointee = 0
    return attempt < 1 ? 1 : 0
}

@_cdecl("runtime_test_flow_flat_map_to_pair_flow")
func runtime_test_flow_flat_map_to_pair_flow(_: Int, _ value: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    return runtimeFlowOf([value, value + 10])
}

@Suite(.runtimeIsolation(.gcAndFlow, resetAdditionalState: {
    runtimeFlowTestState.reset()
    runtimeFlowErrorTestState.reset()
}))
struct RuntimeFlowTests {
    @Test func testChainedTakeAppliesAllTakeStepsAndResetsPerCollect() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let firstTake = kk_flow_emit(flowHandle, 3, RuntimeFlowTag.take.rawValue)
        let chainedTake = kk_flow_emit(firstTake, 2, RuntimeFlowTag.take.rawValue)

        _ = kk_flow_collect(chainedTake, collectorPtr, 0, 0)
        let snapshot1 = runtimeFlowTestState.snapshot()
        #expect(snapshot1.values == [1, 2], "Both take steps should be applied in a chain.")
        // Emitter should stop after take(2) terminates: 2 delivered + 1 that sees sentinel = 3.
        #expect(snapshot1.emitCalls <= 3, "Emitter should stop early after chained take exhaustion.")

        runtimeFlowTestState.reset()
        _ = kk_flow_collect(chainedTake, collectorPtr, 0, 0)
        let snapshot2 = runtimeFlowTestState.snapshot()
        #expect(snapshot2.values == [1, 2], "take counters should reset on each collect.")
        #expect(snapshot2.emitCalls <= 3, "Emitter should stop early on re-collect too.")
    }

    // A non-capturing `flow { }` emitter keeps the direct `(outThrown)` ABI and
    // is invoked synchronously from collect. When its suspend wrapper relays
    // COROUTINE_SUSPENDED into an ambient continuation (the collect caller's
    // state, e.g. inside `runBlocking`), the sentinel surfaced as a normal
    // result and the collection finished after the first suspension —
    // `flow { emit(1); delay(1); emit(2) }` delivered only `1`.
    @Test func testDirectEmitterSuspensionDeliversEveryValueInsideAmbientContinuation() {
        let wrapperPtr = unsafeBitCast(
            runtime_test_flow_suspending_emitter_wrapper as RuntimeFlowEmitterEntry,
            to: Int.self
        )
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        let flowHandle = kk_flow_create(wrapperPtr, 0)

        // Install an ambient continuation so the wrapper's suspend relay sees a
        // caller, matching a `collect` invoked inside a running coroutine.
        let caller = kk_coroutine_continuation_new(9302)
        defer { _ = kk_coroutine_state_exit(caller, 0) }
        let previousAmbient = RuntimeContinuationState.current
        RuntimeContinuationState.current = runtimeContinuationState(from: caller)
        defer { RuntimeContinuationState.current = previousAmbient }

        _ = kk_flow_collect(flowHandle, collectorPtr, 0, 0)

        #expect(runtimeFlowTestState.snapshot().values == [1, 2])
    }

    @Test func testMapThrowTerminatesFlowAndSkipsSubsequentEmits() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let mapPtr = unsafeBitCast(runtime_test_flow_map_throw_on_two as RuntimeFlowUnaryEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let mapped = kk_flow_emit(flowHandle, mapPtr, RuntimeFlowTag.map.rawValue)
        _ = kk_flow_collect(mapped, collectorPtr, 0, 0)

        let snapshot = runtimeFlowTestState.snapshot()
        #expect(snapshot.values == [1], "Values after a thrown map step must not reach collector.")
        #expect(snapshot.mapCalls == 2, "Map should run for values 1 and 2, then terminate.")
        #expect(snapshot.collectorCalls == 1)
        // Emitter should stop early: value 1 ok, value 2 throws -> terminated.
        // Value 3 emitted -> sees stop sentinel and breaks. So emitCalls <= 3.
        #expect(snapshot.emitCalls <= 3, "Emitter should stop early after map throw terminates pipeline.")
    }

    @Test func testFilterMapTakePipelinePreservesOrderAndStopsAfterTake() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let filterPtr = unsafeBitCast(runtime_test_flow_filter_even as RuntimeFlowUnaryEntry, to: Int.self)
        let mapPtr = unsafeBitCast(runtime_test_flow_map_double as RuntimeFlowUnaryEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let filtered = kk_flow_emit(flowHandle, filterPtr, RuntimeFlowTag.filter.rawValue)
        let mapped = kk_flow_emit(filtered, mapPtr, RuntimeFlowTag.map.rawValue)
        let taken = kk_flow_emit(mapped, 1, RuntimeFlowTag.take.rawValue)

        _ = kk_flow_collect(taken, collectorPtr, 0, 0)

        let snapshot = runtimeFlowTestState.snapshot()
        #expect(snapshot.values == [4], "filter/map/take pipeline should keep order and stop after one element.")
        // Lazy per-element semantics: only values 1 and 2 are processed (1 is
        // filtered out, 2 passes filter+map and take(1) stops further processing).
        #expect(snapshot.filterCalls == 2, "Filter runs lazily per element; stops after take(1) is satisfied.")
        #expect(snapshot.mapCalls == 1, "Map runs only for the single element that passed filter before take exhausted.")
        #expect(snapshot.collectorCalls == 1)
        // Verify the *source emitter* stops early rather than iterating all 4 elements.
        // Element 1 emitted -> filtered out. Element 2 emitted -> passes filter, map, take(1) delivers and terminates.
        // Element 3 emitted -> sees stop sentinel, emitter breaks. So emitCalls <= 3.
        #expect(snapshot.emitCalls <= 3, "Emitter should stop early once take(1) terminates the pipeline.")
    }

    @Test func testCollectorThrowTerminatesFlowAfterFirstCollectedValue() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let throwingCollectorPtr = unsafeBitCast(runtime_test_flow_collect_throw_on_first as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        var thrown = 0
        _ = kk_flow_collect(flowHandle, throwingCollectorPtr, 0, 0, &thrown)
        #expect(thrown == 1, "Collector failures must propagate through collect's thrown channel.")

        let snapshot = runtimeFlowTestState.snapshot()
        #expect(snapshot.values == [1], "Collector throw should stop subsequent emissions.")
        #expect(snapshot.collectorCalls == 1)
        // Emitter should stop early: value 1 delivered -> collector throws -> terminated.
        // Value 2 emitted -> sees stop sentinel and breaks. So emitCalls <= 2.
        #expect(snapshot.emitCalls <= 2, "Emitter should stop early after collector throw terminates pipeline.")
    }

    @Test func testCapturingEmitterCanBeCollectedRepeatedly() {
        let continuation = kk_coroutine_continuation_new(0)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, 3)
        let emitterPtr = unsafeBitCast(
            runtime_test_flow_capturing_emitter as @convention(c) (Int) -> Int,
            to: Int.self
        )
        let flowHandle = kk_flow_create(emitterPtr, continuation)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        for _ in 0 ..< 2 {
            runtimeFlowTestState.reset()
            var thrown = 0
            _ = kk_flow_collect(flowHandle, collectorPtr, 0, 0, &thrown)
            #expect(thrown == 0)
            #expect(runtimeFlowTestState.snapshot().values == [3])
        }
    }

    @Test func testTakeFollowedByRejectAllFilterTerminatesOverLargeSource() {
        // Regression: .take(n) followed by a filter that drops everything must still
        // terminate promptly -- the take counter exhaustion must propagate even when
        // downstream ops drop the element via early return.
        // Also validates that the *source emitter* stops early (important for infinite streams).
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_large_source as RuntimeFlowEmitterEntry, to: Int.self)
        let filterPtr = unsafeBitCast(runtime_test_flow_filter_reject_all as RuntimeFlowUnaryEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let taken = kk_flow_emit(flowHandle, 3, RuntimeFlowTag.take.rawValue)
        let filtered = kk_flow_emit(taken, filterPtr, RuntimeFlowTag.filter.rawValue)

        _ = kk_flow_collect(filtered, collectorPtr, 0, 0)

        let snapshot = runtimeFlowTestState.snapshot()
        // The filter rejects everything so nothing reaches the collector.
        #expect(snapshot.values == [], "No elements should pass the reject-all filter.")
        // take(3) allows exactly 3 elements through before terminating.
        // The filter runs on each of those 3 elements but rejects them all.
        #expect(snapshot.filterCalls == 3, "Filter should run exactly take(n) times, then pipeline terminates.")
        #expect(snapshot.collectorCalls == 0, "Collector should never be called when filter rejects all.")
        // The emitter should stop after take(3) terminates the pipeline, NOT iterate
        // all 10,000 elements. We allow take(n)+1 emits because the (n+1)th emit is
        // where the emitter observes the stop sentinel.
        #expect(snapshot.emitCalls <= 4, "Emitter should stop around take(n) rather than iterating the whole 10,000-element source.")
    }

    @Test func testFlowTypeSurvivesRetainAndIsRemovedOnFinalRelease() {
        let flow = kk_flow_create(0, 0)
        let derived = kk_flow_emit(flow, 1, RuntimeFlowTag.take.rawValue)
        let flowToken = nominalTypeToken(for: "kotlinx.coroutines.flow.Flow")
        #expect(kk_op_is(flow, flowToken) == 1)
        #expect(kk_op_is(derived, flowToken) == 1)
        _ = __kk_flow_retain(flow)
        _ = __kk_flow_release(flow)
        #expect(kk_op_is(flow, flowToken) == 1)
        _ = __kk_flow_release(flow)
        #expect(runtimeObjectTypeID(rawValue: flow) == nil)
        _ = __kk_flow_release(derived)
        #expect(runtimeObjectTypeID(rawValue: derived) == nil)
    }

    @Test func testFlowRetainReleaseKeepsHandleAliveUntilLastRelease() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let retained = __kk_flow_retain(flowHandle)
        #expect(retained == flowHandle)

        _ = __kk_flow_release(flowHandle)

        runtimeFlowTestState.reset()
        _ = kk_flow_collect(retained, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [1, 2, 3, 4])

        _ = __kk_flow_release(retained)

        runtimeFlowTestState.reset()
        _ = kk_flow_collect(retained, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [])
    }

    @Test(arguments: [0, 1, 3])
    func testLoopBorrowingLeavesOnlyScopeOwnership(iterations: Int) {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        let handle = kk_flow_create(emitterPtr, 0)
        let key = UInt(handle)

        for _ in 0 ..< iterations {
            let borrowed = __kk_flow_retain(handle)
            runtimeFlowTestState.reset()
            _ = kk_flow_collect(borrowed, collectorPtr, 0, 0)
            #expect(runtimeFlowTestState.snapshot().values == [1, 2, 3, 4])
            _ = __kk_flow_release(borrowed)
            #expect(runtimeStorage.withFlowLock { $0.flowRetainCounts[key] } == 1)
            #expect(runtimeStorage.withFlowLock { $0.flowHandles[key] != nil })
        }

        _ = __kk_flow_release(handle)
        #expect(runtimeStorage.withFlowLock { $0.flowRetainCounts[key] } == nil)
        #expect(runtimeStorage.withFlowLock { $0.flowHandles[key] == nil })
    }

    // MARK: - Cold stream semantics tests (STDLIB-088)

    @Test func testColdStreamReExecutesEmitterOnEachCollect() {
        // Verify emitter runs fresh for every collect call by using a
        // counting emitter that increments a global counter on each invocation.
        runtimeFlowEmitterCallCounter.reset()
        let emitterPtr = unsafeBitCast(runtime_test_flow_counting_emitter as RuntimeFlowEmitterEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)

        #expect(runtimeFlowEmitterCallCounter.count == 0, "Emitter should not run before collect.")

        _ = kk_flow_collect(flowHandle, collectorPtr, 0, 0)
        let firstCollect = runtimeFlowTestState.snapshot().values
        #expect(firstCollect == [1, 2, 3, 4])
        #expect(runtimeFlowEmitterCallCounter.count == 1, "Emitter should run exactly once after first collect.")

        runtimeFlowTestState.reset()
        _ = kk_flow_collect(flowHandle, collectorPtr, 0, 0)
        let secondCollect = runtimeFlowTestState.snapshot().values
        #expect(secondCollect == [1, 2, 3, 4], "Cold stream should re-emit on each collect.")
        #expect(runtimeFlowEmitterCallCounter.count == 2, "Emitter should run again on second collect (cold stream).")
    }

    @Test func testCapturingColdStreamUsesFreshContinuationOnEachCollect() {
        let emitter = unsafeBitCast(runtime_test_capturing_flow_emitter as RuntimeCapturingFlowEmitterEntry, to: Int.self)
        let continuation = kk_coroutine_continuation_new(101)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, 7)
        let flow = kk_flow_create(emitter, continuation)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        for _ in 0..<2 {
            runtimeFlowTestState.reset()
            var thrown = 0
            _ = kk_flow_collect(flow, collectorPtr, 0, 0, &thrown)
            #expect(thrown == 0)
            #expect(runtimeFlowTestState.snapshot().values == [7])
        }
        _ = __kk_flow_release(flow)
    }

    @Test func testCapturedColdStreamReExecutesAfterContinuationCompletes() {
        let continuation = kk_coroutine_continuation_new(0)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, 2)
        _ = kk_coroutine_launcher_arg_set(continuation, 1, 7)
        _ = kk_coroutine_launcher_arg_set(continuation, 2, 8)
        let emitterPtr = unsafeBitCast(
            runtime_test_flow_completing_captured_emitter as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        let source = kk_flow_create(emitterPtr, continuation)
        let derived = kk_flow_emit(source, 1, RuntimeFlowTag.take.rawValue)

        let testRuns = [
            (flow: source, expectedValues: [7, 8]),
            (flow: derived, expectedValues: [7]),
            (flow: source, expectedValues: [7, 8]),
            (flow: derived, expectedValues: [7]),
        ]
        for run in testRuns {
            runtimeFlowTestState.reset()
            _ = kk_flow_collect(run.flow, collectorPtr, 0, 0)
            #expect(runtimeFlowTestState.snapshot().values == run.expectedValues)
        }
    }

    @Test func testCapturedEmitterGetsFreshContinuationOnEachCollect() {
        typealias CapturedEmitter = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
        let emitter = unsafeBitCast(runtime_test_flow_completing_captured_emitter as CapturedEmitter, to: Int.self)
        let collector = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        let template = kk_coroutine_continuation_new(0)
        _ = kk_coroutine_launcher_arg_set(template, 0, 2)
        _ = kk_coroutine_launcher_arg_set(template, 1, 7)
        _ = kk_coroutine_launcher_arg_set(template, 2, 9)
        let flow = kk_flow_create(emitter, template)
        let derived = kk_flow_emit(flow, 1, RuntimeFlowTag.take.rawValue)
        defer {
            _ = __kk_flow_release(flow)
            _ = __kk_flow_release(derived)
        }

        let testRuns = [
            (handle: flow, expectedValues: [7, 9]),
            (handle: flow, expectedValues: [7, 9]),
            (handle: derived, expectedValues: [7]),
            (handle: derived, expectedValues: [7]),
            (handle: flow, expectedValues: [7, 9]),
        ]
        for run in testRuns {
            runtimeFlowTestState.reset()
            _ = kk_flow_collect(run.handle, collector, 0, 0)
            #expect(runtimeFlowTestState.snapshot().values == run.expectedValues)
        }
    }

    @Test func testCapturedEmitterFailureReachesCallerState() {
        typealias CapturedEmitter = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
        let emitter = unsafeBitCast(runtime_test_flow_throwing_captured_emitter as CapturedEmitter, to: Int.self)
        let collector = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        let template = kk_coroutine_continuation_new(0)
        _ = kk_coroutine_launcher_arg_set(template, 0, 0)
        let flow = kk_flow_create(emitter, template)
        let buffered = kk_flow_emit(flow, 1, RuntimeFlowTag.buffer.rawValue)
        let callerKey = RuntimeCoroutineScopeTaskKey.currentTaskKey
        let previousState = RuntimeContinuationState.current
        let callerState = RuntimeContinuationState(functionID: 0)
        RuntimeContinuationState.installState(callerState, forTask: callerKey)
        defer {
            RuntimeContinuationState.installState(previousState, forTask: callerKey)
            _ = __kk_flow_release(flow)
            _ = __kk_flow_release(buffered)
        }

        for handle in [flow, buffered] {
            callerState.thrownException = 0
            #expect(kk_flow_collect(handle, collector, 0, 0) == 42)
            #expect(callerState.thrownException == 42)
            #expect(RuntimeContinuationState.current === callerState)

            callerState.thrownException = 0
            var thrown = 0
            #expect(kk_flow_collect(handle, collector, 0, 0, &thrown) == 42)
            #expect(thrown == 42)
            #expect(callerState.thrownException == 0)
            #expect(RuntimeContinuationState.current === callerState)
        }
    }

    @Test func testColdCapturingEmitterGetsFreshContinuationOnEachCollect() {
        let emitterPtr = unsafeBitCast(
            runtime_test_flow_capturing_cold_emitter as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        let template = kk_coroutine_continuation_new(101)
        _ = kk_coroutine_launcher_arg_set(template, 0, 42)
        let flow = kk_flow_create(emitterPtr, template)
        let mapped = kk_flow_emit(flow, unsafeBitCast(runtime_test_flow_map_double as RuntimeFlowUnaryEntry, to: Int.self), RuntimeFlowTag.map.rawValue)
        for _ in 0 ..< 2 {
            runtimeFlowTestState.reset()
            _ = kk_flow_collect(flow, collectorPtr, 0, 0)
            #expect(runtimeFlowTestState.snapshot().values == [42])
            runtimeFlowTestState.reset()
            _ = kk_flow_collect(mapped, collectorPtr, 0, 0)
            #expect(runtimeFlowTestState.snapshot().values == [84])
        }
    }

    @Test func testLazyMapOnlyProcessesNeededElements() {
        // With take(2), map should only run for the first 2 source elements.
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let mapPtr = unsafeBitCast(runtime_test_flow_map_double as RuntimeFlowUnaryEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let mapped = kk_flow_emit(flowHandle, mapPtr, RuntimeFlowTag.map.rawValue)
        let taken = kk_flow_emit(mapped, 2, RuntimeFlowTag.take.rawValue)

        _ = kk_flow_collect(taken, collectorPtr, 0, 0)

        let snapshot = runtimeFlowTestState.snapshot()
        #expect(snapshot.values == [2, 4], "take(2) after map should yield first 2 mapped values.")
        #expect(snapshot.mapCalls == 2, "Lazy: map should only run for the 2 elements before take exhausted.")
    }

    @Test func testOnEachDoesNotTransformValues() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let onEachPtr = unsafeBitCast(runtime_test_flow_map_double as RuntimeFlowUnaryEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let withOnEach = kk_flow_emit(flowHandle, onEachPtr, RuntimeFlowTag.onEach.rawValue)

        _ = kk_flow_collect(withOnEach, collectorPtr, 0, 0)

        let snapshot = runtimeFlowTestState.snapshot()
        // onEach runs the action but does not change the value.
        #expect(snapshot.values == [1, 2, 3, 4], "onEach should not transform values.")
        #expect(snapshot.mapCalls == 4, "onEach action should run for all elements.")
    }

    @Test func testDistinctUntilChangedFiltersConsecutiveDuplicates() {
        // Emit: 1, 1, 2, 2, 3, 1
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_with_dupes as RuntimeFlowEmitterEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let distinct = kk_flow_emit(flowHandle, 0, RuntimeFlowTag.distinctUntilChanged.rawValue)

        _ = kk_flow_collect(distinct, collectorPtr, 0, 0)

        let snapshot = runtimeFlowTestState.snapshot()
        #expect(snapshot.values == [1, 2, 3, 1], "distinctUntilChanged should remove consecutive duplicates.")
    }

    // KSP-674: kk_flow_of / kk_flow_empty / kk_flow_as_flow removed. flowOf /
    // emptyFlow / Iterable.asFlow are now Kotlin source; their end-to-end
    // behavior is covered by CodegenBackend integration tests and the
    // Tests/SharedFixtures/Kotlin/flow_builders.kt kotlinc diff case. The cold
    // fixed-value flow primitive (RuntimeFlowHandle fixedValues / emitter) that
    // backed them is still exercised via runtimeFlowOf(...) below and the
    // zip/merge/combine/share_in tests.

    @Test func testFlowFirst() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let flowHandle = kk_flow_create(emitterPtr, 0)
        let result = __kk_flow_first(flowHandle, 0)
        #expect(result == 1, "first() should return the first emitted value.")
    }

    @Test func testFlowFirstWithFilter() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let filterPtr = unsafeBitCast(runtime_test_flow_filter_even as RuntimeFlowUnaryEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let filtered = kk_flow_emit(flowHandle, filterPtr, RuntimeFlowTag.filter.rawValue)
        let result = __kk_flow_first(filtered, 0)
        #expect(result == 2, "first() after filter(even) should return 2.")
    }

    @Test func testFlowCount() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let flowHandle = kk_flow_create(emitterPtr, 0)
        let result = __kk_flow_count(flowHandle, 0)
        #expect(result == 4, "count() should return number of emitted elements.")
    }

    @Test func testFlowCountWithFilter() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let filterPtr = unsafeBitCast(runtime_test_flow_filter_even as RuntimeFlowUnaryEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let filtered = kk_flow_emit(flowHandle, filterPtr, RuntimeFlowTag.filter.rawValue)
        let result = __kk_flow_count(filtered, 0)
        #expect(result == 2, "count() after filter(even) on [1,2,3,4] should return 2.")
    }

    @Test func testFlowToList() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let mapPtr = unsafeBitCast(runtime_test_flow_map_double as RuntimeFlowUnaryEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let mapped = kk_flow_emit(flowHandle, mapPtr, RuntimeFlowTag.map.rawValue)
        let listHandle = __kk_flow_to_list(mapped, 0)

        let size = kk_list_size(listHandle)
        #expect(size == 4)
        #expect(kk_list_get(listHandle, 0) == 2)
        #expect(kk_list_get(listHandle, 1) == 4)
        #expect(kk_list_get(listHandle, 2) == 6)
        #expect(kk_list_get(listHandle, 3) == 8)
    }

    @Test func testFlowFold() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let foldOpPtr = unsafeBitCast(runtime_test_flow_fold_add as RuntimeFlowFoldEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let result = __kk_flow_fold(flowHandle, 0, foldOpPtr, 0)
        #expect(result == 10, "fold with + and initial 0 on [1,2,3,4] should yield 10.")
    }

    @Test func testFlowReduce() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let reduceOpPtr = unsafeBitCast(runtime_test_flow_fold_add as RuntimeFlowFoldEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let result = __kk_flow_reduce(flowHandle, reduceOpPtr, 0)
        #expect(result == 10, "reduce with + on [1,2,3,4] should yield 10.")
    }

    @Test func testTakeZeroEmitsNothing() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let taken = kk_flow_emit(flowHandle, 0, RuntimeFlowTag.take.rawValue)

        _ = kk_flow_collect(taken, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [], "take(0) should emit nothing.")
    }

    @Test func testDebounceKeepsLatestValueInBurst() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_burst_1_2_3 as RuntimeFlowEmitterEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let debounced = kk_flow_emit(flowHandle, 1, RuntimeFlowTag.debounce.rawValue)

        _ = kk_flow_collect(debounced, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [3], "debounce should keep only the last value in a tight burst.")
    }

    @Test func testSamplePicksLatestValuePerTick() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_spaced_1_2_3 as RuntimeFlowEmitterEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let sampled = kk_flow_emit(flowHandle, 1, RuntimeFlowTag.sample.rawValue)

        _ = kk_flow_collect(sampled, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [1, 2, 3], "sample should emit the latest value available at each sampling tick.")
    }

    @Test func testConflateCollapsesSameTimestampBurst() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_burst_1_2_3 as RuntimeFlowEmitterEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let conflated = kk_flow_emit(flowHandle, 0, RuntimeFlowTag.conflate.rawValue)

        _ = kk_flow_collect(conflated, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [3], "conflate should keep the latest value from a same-timestamp burst.")
    }

    // KSP-676: MutableStateFlow / StateFlow / Flow.stateIn are bundled Kotlin
    // source now; behavior is covered by Tests/SharedFixtures/Kotlin/state_flow_kotlin.kt
    // and StdlibArtifactRegressionTests instead of runtime-handle tests.

    @Test func testCatchConsumesUpstreamFailure() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_emitter_values_1_2_3_4 as RuntimeFlowEmitterEntry, to: Int.self)
        let mapPtr = unsafeBitCast(runtime_test_flow_map_throw_on_two as RuntimeFlowUnaryEntry, to: Int.self)
        let catchPtr = unsafeBitCast(runtime_test_flow_catch_record as RuntimeFlowUnaryEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let mapped = kk_flow_emit(flowHandle, mapPtr, RuntimeFlowTag.map.rawValue)
        let caught = kk_flow_emit(mapped, catchPtr, RuntimeFlowTag.catchHandler.rawValue)

        _ = kk_flow_collect(caught, collectorPtr, 0, 0)

        #expect(runtimeFlowTestState.snapshot().values == [1])
        #expect(runtimeFlowErrorTestState.snapshot().catchCalls == 1)
    }

    @Test func testRetryRetriesUpstreamAndEventuallySucceeds() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_retry_emitter_fail_once as RuntimeFlowEmitterEntry, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let retried = kk_flow_emit(flowHandle, 1, RuntimeFlowTag.retry.rawValue)

        _ = kk_flow_collect(retried, collectorPtr, 0, 0)

        #expect(runtimeFlowTestState.snapshot().values == [1, 1, 2])
        #expect(runtimeFlowErrorTestState.snapshot().retryEmitterInvocations == 2)
    }

    @Test func testRetryWhenStopsWhenPredicateReturnsFalse() {
        let emitterPtr = unsafeBitCast(runtime_test_flow_retry_emitter_always_fail as RuntimeFlowEmitterEntry, to: Int.self)
        let retryWhenPtr = unsafeBitCast(runtime_test_flow_retry_when_allow_once as @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowHandle = kk_flow_create(emitterPtr, 0)
        let retried = kk_flow_emit(flowHandle, retryWhenPtr, RuntimeFlowTag.retryWhen.rawValue)

        _ = kk_flow_collect(retried, collectorPtr, 0, 0)

        let errorSnapshot = runtimeFlowErrorTestState.snapshot()
        #expect(runtimeFlowTestState.snapshot().values == [7, 7])
        #expect(errorSnapshot.alwaysFailEmitterInvocations == 2)
        #expect(errorSnapshot.retryWhenAttempts == [0, 1])
    }

    // MARK: - TEST-CORO-003: advanced coroutine flow sources

    @Test func advancedFlowConstructionIsColdAndNonthrowing() throws {
        let emitter: RuntimeFlowEmitterEntry = { thrown in
            runtimeFlowTestState.recordEmitCall()
            thrown?.pointee = 0
            return 0
        }
        let mapper: RuntimeFlowUnaryEntry = { _, value, thrown in
            runtimeFlowTestState.recordMapCall()
            thrown?.pointee = 0
            return runtimeFlowOf([value])
        }
        let combiner: RuntimeFlowFoldEntry = { _, left, right, thrown in
            runtimeFlowTestState.recordMapCall()
            thrown?.pointee = 0
            return left + right
        }
        let source = kk_flow_create(unsafeBitCast(emitter, to: Int.self), 0)
        let other = kk_flow_create(unsafeBitCast(emitter, to: Int.self), 0)
        let array = kk_array_new(2)
        _ = kk_array_set(array, 0, source, nil)
        _ = kk_array_set(array, 1, other, nil)
        let mapperPtr = unsafeBitCast(mapper, to: Int.self)
        let combinerPtr = unsafeBitCast(combiner, to: Int.self)
        for (name, handle, arity) in [
            ("__kk_flow_zip", __kk_flow_zip(source, other, combinerPtr, 0), 4),
            ("__kk_flow_combine", __kk_flow_combine(source, other, combinerPtr, 0), 4),
            ("__kk_flow_merge", __kk_flow_merge(array, 2, 0), 3),
            ("__kk_flow_flat_map_concat", __kk_flow_flat_map_concat(source, mapperPtr, 0), 3),
            ("__kk_flow_flat_map_merge", __kk_flow_flat_map_merge(source, mapperPtr, 0), 3),
            ("__kk_flow_flat_map_latest", __kk_flow_flat_map_latest(source, mapperPtr, 0), 3),
        ] {
            #expect(handle != 0)
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == Array(repeating: RuntimeABICType.intptr.rawValue, count: arity))
        }
        let state = runtimeFlowTestState.snapshot()
        #expect(state.emitCalls == 0 && state.mapCalls == 0 && state.collectorCalls == 0)
        for name in ["kk_flow_collect", "__kk_flow_collectLatest", "__kk_flow_flat_map_latest_external"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            let hasThrownResult = spec.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
        }
    }

    @Test func testAdvancedFlowZipCombinesMatchingPairsAndStopsAtShorterInput() {
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        let combinerPtr = unsafeBitCast(runtime_test_flow_fold_add as RuntimeFlowFoldEntry, to: Int.self)

        let leftFlow = runtimeFlowOf([1, 2, 3])
        let rightFlow = runtimeFlowOf([10, 20])
        let zipped = __kk_flow_zip(leftFlow, rightFlow, combinerPtr, 0)

        _ = kk_flow_collect(zipped, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [11, 22], "zip should stop at the shorter source and combine pairwise")
    }

    @Test func testAdvancedFlowCombineRepeatsLatestValuesWhenLengthsDiffer() {
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        let combinerPtr = unsafeBitCast(runtime_test_flow_fold_add as RuntimeFlowFoldEntry, to: Int.self)

        let leftFlow = runtimeFlowOf([1, 2])
        let rightFlow = runtimeFlowOf([10, 20, 30])
        let combined = __kk_flow_combine(leftFlow, rightFlow, combinerPtr, 0)

        _ = kk_flow_collect(combined, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [11, 22, 32], "combine should repeat the latest value from the shorter source")
    }

    @Test func testAdvancedFlowMergeConcatenatesInputFlowsInOrder() {
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)

        let flowArray = kk_array_new(3)
        let first = runtimeFlowOf([1, 2])
        let second = runtimeFlowOf([3])
        let third = runtimeFlowOf([4, 5])
        _ = kk_array_set(flowArray, 0, first, nil)
        _ = kk_array_set(flowArray, 1, second, nil)
        _ = kk_array_set(flowArray, 2, third, nil)

        let merged = __kk_flow_merge(flowArray, 3, 0)

        _ = kk_flow_collect(merged, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [1, 2, 3, 4, 5], "merge should concatenate flows in the provided order")
    }

    @Test func testAdvancedFlowFlatMapVariantsUseConcatMergeAndLatestSemantics() {
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        let mapperPtr = unsafeBitCast(runtime_test_flow_flat_map_to_pair_flow as RuntimeFlowUnaryEntry, to: Int.self)

        let source = runtimeFlowOf([1, 2])

        let concat = __kk_flow_flat_map_concat(source, mapperPtr, 0)
        _ = kk_flow_collect(concat, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [1, 11, 2, 12], "flatMapConcat should append each inner flow in source order")

        runtimeFlowTestState.reset()
        let merge = __kk_flow_flat_map_merge(source, mapperPtr, 0)
        _ = kk_flow_collect(merge, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [1, 11, 2, 12], "flatMapMerge should match concat in the synchronous runtime")

        runtimeFlowTestState.reset()
        let latest = __kk_flow_flat_map_latest(source, mapperPtr, 0)
        _ = kk_flow_collect(latest, collectorPtr, 0, 0)
        #expect(runtimeFlowTestState.snapshot().values == [1, 11, 2, 12], "completed inner flows should keep their emissions")
    }

    @Test func testFlatMapLatestCancelsPreviousSuspendedInnerAndKeepsItsEmittedValue() {
        let mapperPtr = unsafeBitCast(
            runtime_test_flow_flat_map_latest_mapper as RuntimeFlowUnaryEntry,
            to: Int.self
        )
        let collectorPtr = unsafeBitCast(runtime_test_flow_collect_store as RuntimeFlowCollectorEntry, to: Int.self)
        let source = runtimeFlowOf([1, 2, 3])
        let latest = __kk_flow_flat_map_latest(source, mapperPtr, 0)
        var thrown = 0

        let result = kk_flow_collect(latest, collectorPtr, 0, 0, &thrown)

        #expect(result == 0)
        #expect(thrown == 0)
        #expect(runtimeFlowTestState.snapshot().values == [10, 20, 30, 3])
    }

    @Test func testCollectLatestCancelsSuspendedCollectorsAndWaitsForLastValue() {
        let recorder = RuntimeFlowLatestTestRecorder(delayMillis: 40)
        let recorderHandle = Int(bitPattern: Unmanaged.passUnretained(recorder).toOpaque())
        let collectorPtr = unsafeBitCast(
            runtime_test_flow_latest_suspend_collector as RuntimeFlowSuspendCollectorEntry,
            to: Int.self
        )
        let flow = runtimeFlowOf([1, 2, 3])
        var thrown = 0

        let result = __kk_flow_collectLatest(flow, collectorPtr, recorderHandle, 273_701, &thrown)

        let snapshot = recorder.snapshot()
        #expect(result == 0)
        #expect(thrown == 0)
        #expect(snapshot.started == [1, 2, 3])
        #expect(snapshot.completed == [3], "only the final suspended collector should complete")
    }

    @Test func testCollectLatestStopsAfterCollectorFailure() {
        let expectedFailure = runtimeAllocateIllegalStateException(message: "collectLatest action failed")
        let recorder = RuntimeFlowLatestTestRecorder(delayMillis: 100, throwOnValue: 2, thrownException: expectedFailure)
        let recorderHandle = Int(bitPattern: Unmanaged.passUnretained(recorder).toOpaque())
        let collectorPtr = unsafeBitCast(
            runtime_test_flow_latest_suspend_collector as RuntimeFlowSuspendCollectorEntry,
            to: Int.self
        )
        let flow = runtimeFlowOf([1, 2, 3])
        var thrown = 0

        let result = __kk_flow_collectLatest(flow, collectorPtr, recorderHandle, 273_701, &thrown)

        #expect(result == expectedFailure)
        #expect(thrown == expectedFailure)
        #expect(recorder.snapshot().started == [1, 2], "the collector failure should stop later upstream values")
    }

    @Test func testCollectLatestPropagatesCallerCancellationIntoActiveCollector() {
        let callerJob = RuntimeJobHandle()
        callerJob.markStarted()
        let callerJobHandle = runtimeRegisterObject(callerJob)
        let previousJob = RuntimeJobHandle.current
        RuntimeJobHandle.current = callerJob
        let recorder = RuntimeFlowLatestTestRecorder(delayMillis: 1_000) { _ in
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(10)) {
                _ = callerJob.cancel(message: "Runtime flow test cancelled")
            }
        }
        let recorderHandle = Int(bitPattern: Unmanaged.passUnretained(recorder).toOpaque())
        let collectorPtr = unsafeBitCast(
            runtime_test_flow_latest_suspend_collector as RuntimeFlowSuspendCollectorEntry,
            to: Int.self
        )
        var thrown = 0

        let start = DispatchTime.now().uptimeNanoseconds
        let result = __kk_flow_collectLatest(
            runtimeFlowOf([1]), collectorPtr, recorderHandle, 273_701, &thrown
        )
        let elapsedMillis = (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000

        RuntimeJobHandle.current = previousJob
        _ = runtimeReleaseObject(callerJobHandle)
        #expect(result != 0)
        #expect(kk_is_cancellation_exception(thrown) != 0)
        #expect(elapsedMillis < 500, "caller cancellation should wake the suspended collector before its delay ends")
        #expect(recorder.snapshot().started == [1])
        #expect(recorder.snapshot().completed.isEmpty)
    }
}

// MARK: - Additional test helpers

/// Thread-safe counter to track how many times an emitter function is invoked.
private final class RuntimeFlowEmitterCallCount: @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return _count
    }

    func increment() {
        lock.lock()
        _count += 1
        lock.unlock()
    }

    func reset() {
        lock.lock()
        _count = 0
        lock.unlock()
    }
}

private let runtimeFlowEmitterCallCounter = RuntimeFlowEmitterCallCount()

/// Emitter that emits [1, 2, 3, 4] and increments a call counter each time
/// it is invoked, allowing tests to verify cold-stream re-execution.
@_cdecl("runtime_test_flow_counting_emitter")
func runtime_test_flow_counting_emitter(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeFlowEmitterCallCounter.increment()
    outThrown?.pointee = 0
    for value in 1 ... 4 {
        _ = kk_flow_emit(0, value, RuntimeFlowTag.emit.rawValue)
    }
    return 0
}

@_cdecl("runtime_test_flow_emitter_with_dupes")
func runtime_test_flow_emitter_with_dupes(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    for value in [1, 1, 2, 2, 3, 1] {
        _ = kk_flow_emit(0, value, RuntimeFlowTag.emit.rawValue)
    }
    return 0
}

/// Fold/reduce operation: (closureRaw, acc, value, outThrown) -> acc + value
private typealias RuntimeFlowFoldEntry = @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int

@_cdecl("runtime_test_flow_fold_add")
func runtime_test_flow_fold_add(_: Int, _ acc: Int, _ value: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    return acc + value
}

private func runtimeFlowOf(_ values: [Int]) -> Int {
    let continuation = kk_coroutine_continuation_new(0)
    _ = kk_coroutine_launcher_arg_set(continuation, 0, Int64(values.count))
    for (index, value) in values.enumerated() {
        _ = kk_coroutine_launcher_arg_set(continuation, Int64(index + 1), Int64(value))
    }
    let thunkPtr = unsafeBitCast(
        runtime_test_flow_fixed_values_emitter as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
        to: Int.self
    )
    return kk_flow_create(thunkPtr, continuation)
}
