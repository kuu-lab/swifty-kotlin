import Dispatch
import Foundation
@testable import Runtime
import Testing

// MARK: - Process-wide isolation with per-suite reset policies

enum RuntimeResetScope: Sendable {
    case noReset
    case gcOnly
    case metadataOnly
    case gcAndMetadata
    case gcAndFlow
    case gcAndThreadLocal
    case all
}

/// Applies process-wide runtime isolation to Swift Testing suites, ensuring
/// tests that mutate global runtime state serialize and reset state around each
/// test case.
struct RuntimeIsolationTrait: SuiteTrait, TestTrait, TestScoping {
    let resetScope: RuntimeResetScope
    private let resetAdditionalState: @Sendable () -> Void

    init(
        _ resetScope: RuntimeResetScope = .all,
        resetAdditionalState: @escaping @Sendable () -> Void = {}
    ) {
        self.resetScope = resetScope
        self.resetAdditionalState = resetAdditionalState
    }

    /// Propagate the trait from a suite to every test case in that suite.
    var isRecursive: Bool { true }

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        // A suite itself has no case to isolate. Its recursive children do.
        guard testCase != nil else {
            try await function()
            return
        }

        try await runtimeGate.acquire(testName: test.name)
        defer { runtimeGate.release() }
        guard await resetRuntimeState(for: resetScope, additional: resetAdditionalState) else {
            throw RuntimeIsolationResetTimeoutError(testName: test.name)
        }

        let testResult: Result<Void, Error>
        do {
            try await function()
            testResult = .success(())
        } catch {
            testResult = .failure(error)
        }
        if !(await resetRuntimeState(for: resetScope, additional: resetAdditionalState)) {
            Issue.record("Runtime reset did not reach a quiescent state after \(test.name)")
        }
        try testResult.get()
    }
}

extension SuiteTrait where Self == RuntimeIsolationTrait {
    static func runtimeIsolation(
        _ resetScope: RuntimeResetScope = .all,
        resetAdditionalState: @escaping @Sendable () -> Void = {}
    ) -> RuntimeIsolationTrait {
        RuntimeIsolationTrait(resetScope, resetAdditionalState: resetAdditionalState)
    }
}

/// Tests formerly in the separate parallel product can share the runtime
/// with each other, but never with a suite that resets process-global state.
struct RuntimeParallelUseTrait: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }
    func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        guard testCase != nil else { try await function(); return }
        try await runtimeGate.acquire(.shared, testName: test.name)
        defer { runtimeGate.release(.shared) }
        try await function()
    }
}

extension SuiteTrait where Self == RuntimeParallelUseTrait {
    static var runtimeParallelUse: RuntimeParallelUseTrait { .init() }
}

// Every mutating suite shares this gate; reset policies select cleanup, not locks.
private let runtimeGate = RuntimeIsolationGate()

private struct RuntimeIsolationLockTimeoutError: Error, CustomStringConvertible {
    let testName: String

    var description: String {
        "Runtime test isolation lock timed out for \(testName)"
    }
}

private struct RuntimeIsolationResetTimeoutError: Error, CustomStringConvertible {
    let testName: String

    var description: String {
        "Runtime reset did not reach a quiescent state before \(testName)"
    }
}

/// Safety timeout for acquiring a process-wide runtime isolation lock.
///
/// This gate serializes Swift Testing cases that mutate
/// global runtime state, so it is heavily contended within
/// a single test process. On a CPU-starved host (e.g. a parallel `swift build`
/// running alongside `swift test`) a legitimately-queued waiter can block far
/// longer than a few seconds while the current holder is starved of CPU. The
/// timeout exists only to surface a genuine deadlock, so it is deliberately
/// generous and overridable via `RUNTIME_TEST_ISOLATION_LOCK_TIMEOUT_SECONDS`.
let runtimeIsolationLockWaitTimeout: DispatchTimeInterval = {
    if let raw = ProcessInfo.processInfo.environment["RUNTIME_TEST_ISOLATION_LOCK_TIMEOUT_SECONDS"],
       let seconds = Int(raw), seconds > 0 {
        return .seconds(seconds)
    }
    return .seconds(120)
}()

func runtimeIsolationResetFunctions(for resetScope: RuntimeResetScope) -> [() -> Bool] {
    switch resetScope {
    case .noReset:
        return []
    case .gcOnly:
        return [kk_runtime_reset_gc]
    case .metadataOnly:
        return [{ kk_runtime_reset_metadata(); return true }]
    case .gcAndMetadata:
        return [kk_runtime_reset_gc, { kk_runtime_reset_metadata(); return true }]
    case .gcAndFlow:
        return [kk_runtime_reset_gc, { kk_runtime_reset_flow(); return true }]
    case .gcAndThreadLocal:
        return [kk_runtime_reset_gc, { kk_runtime_reset_thread_local(); return true }]
    case .all:
        return [runtimeTryForceReset]
    }
}

/// Block at most one dispatch worker, never a Swift cooperative worker.
/// The gate is not reentrant: apply one access trait to a test, never nested
/// read/write traits. Unguarded legacy suites are outside this contract.
private final class RuntimeIsolationGate: @unchecked Sendable {
    enum Access: Sendable { case exclusive, shared }
    // Only the serial wait lane admits holders. Readers release from arbitrary
    // executors, so protect the reader count across admission and release.
    private let readerLock = NSLock()
    private var readers = 0
    private let semaphore = DispatchSemaphore(value: 1)
    private let waitLane = DispatchQueue(label: "RuntimeTestIsolation.wait", qos: .userInitiated)

    // Called on the dedicated wait lane, not the cooperative executor.
    private let willWait: @Sendable () -> Void
    init(willWait: @escaping @Sendable () -> Void = {}) { self.willWait = willWait }

    func acquire(_ access: Access = .exclusive, testName: String, timeout: DispatchTimeInterval = runtimeIsolationLockWaitTimeout) async throws {
        try Task.checkCancellation()
        let deadline = DispatchTime.now() + timeout
        let acquired = await withCheckedContinuation { continuation in
            waitLane.async { [self] in
                willWait()
                continuation.resume(returning: admit(access, before: deadline))
            }
        }
        guard acquired else {
            try Task.checkCancellation() // Cancellation takes precedence over timeout.
            throw RuntimeIsolationLockTimeoutError(testName: testName)
        }
        // Cancellation while waiting must neither run the body nor strand the token.
        if Task.isCancelled {
            release(access)
            throw CancellationError()
        }
    }

    private func admit(_ access: Access, before deadline: DispatchTime) -> Bool {
        guard DispatchTime.now() < deadline else { return false }
        if access == .shared, readerLock.withLock({ () -> Bool in
            guard readers > 0 else { return false }
            readers += 1
            return true
        }) { return true }

        // No reader can jump a queued writer: admission is FIFO on waitLane.
        guard semaphore.wait(timeout: deadline) == .success else { return false }
        if access == .shared { readerLock.withLock { readers = 1 } }
        return true
    }

    func release(_ access: Access = .exclusive) {
        if access == .exclusive {
            semaphore.signal()
        } else if readerLock.withLock({ readers -= 1; return readers == 0 }) {
            semaphore.signal()
        }
    }
}

private func resetRuntimeState(
    for resetScope: RuntimeResetScope,
    additional: @escaping @Sendable () -> Void
) async -> Bool {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            let resets = runtimeIsolationResetFunctions(for: resetScope)
            guard !resets.isEmpty else {
                additional()
                continuation.resume(returning: true)
                return
            }
            let deadline = Date().addingTimeInterval(30)
            repeat {
                if runtimeWithQuiescentGCFramesResult({
                    for reset in resets where !reset() { return false }
                    additional()
                    return true
                }) {
                    continuation.resume(returning: true)
                    return
                }
                Thread.sleep(forTimeInterval: 0.001)
            } while Date() < deadline
            continuation.resume(returning: false)
        }
    }
}

@Suite
struct RuntimeIsolationGateTests {
    @Test
    func readersOverlapButExcludeResetsInBothDirections() async throws {
        let gate = RuntimeIsolationGate()
        try await gate.acquire(.shared, testName: "reader 1")
        try await gate.acquire(.shared, testName: "reader 2")
        for _ in 0 ..< 2 {
            await #expect(throws: RuntimeIsolationLockTimeoutError.self) {
                try await gate.acquire(testName: "reset", timeout: .milliseconds(25))
            }
            gate.release(.shared)
        }
        try await gate.acquire(testName: "reset after last reader")
        await #expect(throws: RuntimeIsolationLockTimeoutError.self) {
            try await gate.acquire(.shared, testName: "reader during reset", timeout: .milliseconds(25))
        }
        gate.release()
        try await gate.acquire(.shared, testName: "reader after reset")
        gate.release(.shared)
    }

    @Test
    func queuedWriterCannotBeOvertakenByLaterReaders() async throws {
        let (events, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        var entry = events.makeAsyncIterator()
        let gate = RuntimeIsolationGate { signal.yield(()) }
        try await gate.acquire(.shared, testName: "initial reader")
        _ = await entry.next()
        let writer = Task { try await gate.acquire(testName: "queued writer", timeout: .seconds(2)) }
        _ = await entry.next() // Writer is at the front of the admission lane.
        let laterReader = Task {
            try await gate.acquire(.shared, testName: "later reader", timeout: .milliseconds(150))
            gate.release(.shared)
        }
        gate.release(.shared)
        try await writer.value
        await #expect(throws: RuntimeIsolationLockTimeoutError.self) { try await laterReader.value }
        gate.release()
    }

    @Test
    func runtimeIsolationAsyncWaitersCannotBlockGlobalUnblockWork() async throws {
        let gate = RuntimeIsolationGate()
        try await gate.acquire(testName: "initial holder")
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 512 {
                group.addTask {
                    try await gate.acquire(testName: "async-wait-lane-stress", timeout: .seconds(3))
                    gate.release()
                }
            }
            try await Task.sleep(for: .milliseconds(100))
            DispatchQueue.global().async { gate.release() }
            try await group.waitForAll()
        }
    }

    @Test
    func runtimeIsolationTimeoutDoesNotReleaseAnotherHolderOrLeakToken() async throws {
        let gate = RuntimeIsolationGate()
        try await gate.acquire(testName: "holder")
        for _ in 0 ..< 2 {
            await #expect(throws: RuntimeIsolationLockTimeoutError.self) {
                try await gate.acquire(testName: "expired waiter", timeout: .milliseconds(25))
            }
        }
        gate.release()
        try await gate.acquire(testName: "next holder", timeout: .seconds(1))
        gate.release()
    }

    @Test
    func runtimeIsolationCancelledWaiterLeavesGateUsable() async throws {
        let (events, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        var entry = events.makeAsyncIterator()
        let gate = RuntimeIsolationGate { signal.yield(()) }
        try await gate.acquire(testName: "holder")
        _ = await entry.next() // Drain the holder's entry.
        let waiter = Task {
            try await gate.acquire(testName: "cancelled", timeout: .seconds(2))
            gate.release()
        }
        _ = await entry.next() // Past initial cancellation check, on wait lane; holder still owns token.
        waiter.cancel()
        gate.release()
        await #expect(throws: CancellationError.self) { try await waiter.value }
        try await gate.acquire(testName: "next holder", timeout: .seconds(1))
        gate.release()
    }

    /// Thread-safe observer of the maximum number of holders inside a critical
    /// section, used to assert mutual exclusion under contention.
    private final class RuntimeIsolationConcurrencyProbe: @unchecked Sendable {
        private let lock = NSLock()
        private var current = 0
        private var observedMax = 0

        func enter() -> Int {
            lock.lock()
            defer { lock.unlock() }
            current += 1
            observedMax = max(observedMax, current)
            return current
        }

        func leave() {
            lock.lock()
            defer { lock.unlock() }
            current -= 1
        }

        var maxObserved: Int {
            lock.lock()
            defer { lock.unlock() }
            return observedMax
        }
    }

    // MARK: - Isolation-lock robustness regression tests

    /// Many contenders on a single-token lock must serialize (never overlap) and all
    /// complete, proving acquire/release stays balanced with no leaked token.
    @Test
    func runtimeIsolationLockSerializesConcurrentContenders() async {
        let gate = RuntimeIsolationGate()
        let probe = RuntimeIsolationConcurrencyProbe()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 32 {
                group.addTask {
                    do {
                        try await gate.acquire(testName: "serialize-regression")
                        defer { gate.release() }
                        #expect(probe.enter() == 1)
                        await Task.yield()
                        probe.leave()
                    } catch { Issue.record("Unexpected isolation error: \(error)") }
                }
            }
        }
        #expect(probe.maxObserved == 1)
    }

    @Test
    func queuedCancellationWinsOverTimeoutWithoutUnlockingHolder() async throws {
        let (events, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        var entry = events.makeAsyncIterator()
        let gate = RuntimeIsolationGate { signal.yield(()) }
        try await gate.acquire(testName: "holder")
        defer { gate.release() }
        _ = await entry.next()
        let waiter = Task {
            try await gate.acquire(testName: "cancelled and expired", timeout: .milliseconds(100))
        }
        _ = await entry.next()
        waiter.cancel()
        await #expect(throws: CancellationError.self) { try await waiter.value }
        await #expect(throws: RuntimeIsolationLockTimeoutError.self) {
            try await gate.acquire(testName: "still held", timeout: .milliseconds(25))
        }
    }

}

final class RuntimeCoroutineTestState: @unchecked Sendable {
    private let condition = NSCondition()
    private var launchEventCount = 0
    private var cancelLoopIterations = 0

    func reset() {
        condition.lock()
        launchEventCount = 0
        cancelLoopIterations = 0
        condition.broadcast()
        condition.unlock()
    }

    func launchEventCountSnapshot() -> Int {
        condition.lock()
        defer { condition.unlock() }
        return launchEventCount
    }

    func recordLaunchEvent() {
        condition.lock()
        launchEventCount += 1
        condition.broadcast()
        condition.unlock()
    }

    func waitForLaunchEvent(after baseline: Int, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while launchEventCount <= baseline {
            if !condition.wait(until: deadline) {
                return launchEventCount > baseline
            }
        }
        return true
    }

    func recordCancelLoopIteration() {
        condition.lock()
        cancelLoopIterations += 1
        condition.broadcast()
        condition.unlock()
    }

    func cancelLoopIterationsSnapshot() -> Int {
        condition.lock()
        defer { condition.unlock() }
        return cancelLoopIterations
    }

    func waitForCancelLoopIterations(atLeast minimum: Int, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while cancelLoopIterations < minimum {
            if !condition.wait(until: deadline) {
                return cancelLoopIterations >= minimum
            }
        }
        return true
    }
}

// MARK: - Duration construction helpers (KSP-471)

// kk_duration_from_* per-unit factories were removed in favor of
// kk_duration_toDuration_int/long/double (unit-ordinal based). DurationUnit
// ordinals: 0=NANOSECONDS, 1=MICROSECONDS, 2=MILLISECONDS, 3=SECONDS,
// 4=MINUTES, 5=HOURS, 6=DAYS. These helpers preserve the original per-unit
// construction call shape for Runtime tests.
func durationFromNanoseconds(_ value: Int) -> Int { kk_duration_toDuration_int(value, 0) }
func durationFromMicroseconds(_ value: Int) -> Int { kk_duration_toDuration_int(value, 1) }
func durationFromMilliseconds(_ value: Int) -> Int { kk_duration_toDuration_int(value, 2) }
func durationFromSeconds(_ value: Int) -> Int { kk_duration_toDuration_int(value, 3) }
func durationFromMinutes(_ value: Int) -> Int { kk_duration_toDuration_int(value, 4) }
func durationFromHours(_ value: Int) -> Int { kk_duration_toDuration_int(value, 5) }
func durationFromDays(_ value: Int) -> Int { kk_duration_toDuration_int(value, 6) }

func durationFromMicrosecondsLong(_ value: Int) -> Int { kk_duration_toDuration_long(value, 1) }
func durationFromMinutesLong(_ value: Int) -> Int { kk_duration_toDuration_long(value, 4) }
func durationFromHoursLong(_ value: Int) -> Int { kk_duration_toDuration_long(value, 5) }
func durationFromDaysLong(_ value: Int) -> Int { kk_duration_toDuration_long(value, 6) }

func durationFromSecondsDouble(_ valueBits: Int) -> Int { kk_duration_toDuration_double(valueBits, 3) }
func durationFromDaysDouble(_ valueBits: Int) -> Int { kk_duration_toDuration_double(valueBits, 6) }

// Whole-unit properties live in Kotlin source. Decode the storage
// unit directly so ms-backed durations are not truncated through a saturated ns value.
func durationInWholeMilliseconds(_ handle: Int) -> Int { kk_duration_inWholeMilliseconds(handle) }
func durationInWholeMicroseconds(_ handle: Int) -> Int { Int(runtimeDurationWholeValue(from: handle, unitScale: 1_000)) }
func durationInWholeSeconds(_ handle: Int) -> Int { Int(runtimeDurationWholeValue(from: handle, unitScale: 1_000_000_000)) }
func durationInWholeMinutes(_ handle: Int) -> Int { Int(runtimeDurationWholeValue(from: handle, unitScale: 60_000_000_000)) }
func durationInWholeHours(_ handle: Int) -> Int { Int(runtimeDurationWholeValue(from: handle, unitScale: 3_600_000_000_000)) }
func durationInWholeDays(_ handle: Int) -> Int { Int(runtimeDurationWholeValue(from: handle, unitScale: 86_400_000_000_000)) }

// MARK: - TimeMark operation helpers (KSP-648)

// kk_time_mark_elapsed_now / has_passed_now / has_not_passed_now / plus_duration /
// minus_duration / minus_mark / compare were removed: those operations are now Kotlin
// source (Sources/CompilerCore/Stdlib/kotlin/time/TimeMark.kt) built on the remaining
// __kk_time_mark_* reading bridges. These helpers mirror that Kotlin implementation —
// including its saturating reading arithmetic — so the Runtime tests keep covering the
// bridges and the semantics they feed.
private func timeMarkNegateNanos(_ value: Int) -> Int { value == Int.min ? Int.max : -value }

private func timeMarkAddNanos(_ lhs: Int, _ rhs: Int) -> Int {
    if rhs > 0, lhs > Int.max - rhs { return Int.max }
    if rhs < 0, lhs < Int.min - rhs { return Int.min }
    return lhs + rhs
}

func timeMarkElapsedNow(_ markRaw: Int) -> Int {
    durationFromNanoseconds(timeMarkAddNanos(
        __kk_time_mark_now_reading_nanos(),
        timeMarkNegateNanos(__kk_time_mark_reading_nanos(markRaw))
    ))
}

func timeMarkHasPassedNow(_ markRaw: Int) -> Int {
    kk_duration_inWholeNanoseconds(timeMarkElapsedNow(markRaw)) >= 0 ? 1 : 0
}

func timeMarkHasNotPassedNow(_ markRaw: Int) -> Int {
    kk_duration_inWholeNanoseconds(timeMarkElapsedNow(markRaw)) < 0 ? 1 : 0
}

func timeMarkPlusDuration(_ markRaw: Int, _ durationRaw: Int) -> Int {
    __kk_time_mark_from_reading_nanos(timeMarkAddNanos(
        __kk_time_mark_reading_nanos(markRaw),
        kk_duration_inWholeNanoseconds(durationRaw)
    ))
}

func timeMarkMinusDuration(_ markRaw: Int, _ durationRaw: Int) -> Int {
    __kk_time_mark_from_reading_nanos(timeMarkAddNanos(
        __kk_time_mark_reading_nanos(markRaw),
        timeMarkNegateNanos(kk_duration_inWholeNanoseconds(durationRaw))
    ))
}

func timeMarkMinusMark(_ lhsRaw: Int, _ rhsRaw: Int) -> Int {
    durationFromNanoseconds(timeMarkAddNanos(
        __kk_time_mark_reading_nanos(lhsRaw),
        timeMarkNegateNanos(__kk_time_mark_reading_nanos(rhsRaw))
    ))
}

func timeMarkCompare(_ lhsRaw: Int, _ rhsRaw: Int) -> Int {
    let diffNanos = kk_duration_inWholeNanoseconds(timeMarkMinusMark(lhsRaw, rhsRaw))
    if diffNanos < 0 { return -1 }
    if diffNanos > 0 { return 1 }
    return 0
}
