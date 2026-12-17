import Dispatch
import Foundation
@testable import Runtime
import Testing

// MARK: - Fine-grained lock sets for test isolation

enum RuntimeLockSet: Sendable {
    case none
    case gcOnly
    case metadataOnly
    case flowOnly
    case threadLocalOnly
    case delegateOnly
    case gcAndMetadata
    case gcAndFlow
    case gcAndThreadLocal
    case gcAndDelegate
    case all
}

/// Applies process-wide runtime isolation to Swift Testing suites, ensuring
/// tests that mutate global runtime state serialize and reset state around each
/// test case.
struct RuntimeIsolationTrait: SuiteTrait, TestTrait, TestScoping {
    let lockSet: RuntimeLockSet
    private let resetAdditionalState: @Sendable () -> Void

    init(
        _ lockSet: RuntimeLockSet = .all,
        resetAdditionalState: @escaping @Sendable () -> Void = {}
    ) {
        self.lockSet = lockSet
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

        let acquiredSemaphores = try await acquireSemaphores(
            for: lockSet,
            testName: test.name
        )
        guard await resetRuntimeState(for: lockSet, additional: resetAdditionalState) else {
            releaseSemaphores(acquiredSemaphores)
            throw RuntimeIsolationResetTimeoutError(testName: test.name)
        }

        let testResult: Result<Void, Error>
        do {
            try await function()
            testResult = .success(())
        } catch {
            testResult = .failure(error)
        }
        if !(await resetRuntimeState(for: lockSet, additional: resetAdditionalState)) {
            Issue.record("Runtime reset did not reach a quiescent state after \(test.name)")
        }
        releaseSemaphores(acquiredSemaphores)
        try testResult.get()
    }
}

extension SuiteTrait where Self == RuntimeIsolationTrait {
    static func runtimeIsolation(
        _ lockSet: RuntimeLockSet = .all,
        resetAdditionalState: @escaping @Sendable () -> Void = {}
    ) -> RuntimeIsolationTrait {
        RuntimeIsolationTrait(lockSet, resetAdditionalState: resetAdditionalState)
    }
}

// Per-state semaphores for fine-grained test isolation.
private let gcSemaphore = DispatchSemaphore(value: 1)
private let metadataSemaphore = DispatchSemaphore(value: 1)
private let flowSemaphore = DispatchSemaphore(value: 1)
private let threadLocalSemaphore = DispatchSemaphore(value: 1)
private let delegateSemaphore = DispatchSemaphore(value: 1)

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
/// These `value: 1` semaphores serialize every Swift Testing case that mutates
/// global runtime state, so they are heavily contended within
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

func runtimeIsolationSemaphores(for lockSet: RuntimeLockSet) -> [DispatchSemaphore] {
    switch lockSet {
    case .none:
        return []
    case .gcOnly:
        return [gcSemaphore]
    case .metadataOnly:
        return [metadataSemaphore]
    case .flowOnly:
        return [flowSemaphore]
    case .threadLocalOnly:
        return [threadLocalSemaphore]
    case .delegateOnly:
        return [delegateSemaphore]
    case .gcAndMetadata:
        return [gcSemaphore, metadataSemaphore]
    case .gcAndFlow:
        return [gcSemaphore, flowSemaphore]
    case .gcAndThreadLocal:
        return [gcSemaphore, threadLocalSemaphore]
    case .gcAndDelegate:
        return [gcSemaphore, delegateSemaphore]
    case .all:
        return [gcSemaphore, metadataSemaphore, flowSemaphore, threadLocalSemaphore, delegateSemaphore]
    }
}

func runtimeIsolationResetFunctions(for lockSet: RuntimeLockSet) -> [() -> Bool] {
    switch lockSet {
    case .none:
        return []
    case .gcOnly:
        return [kk_runtime_reset_gc]
    case .metadataOnly:
        return [{ kk_runtime_reset_metadata(); return true }]
    case .flowOnly:
        return [{ kk_runtime_reset_flow(); return true }]
    case .threadLocalOnly:
        return [{ kk_runtime_reset_thread_local(); return true }]
    case .delegateOnly:
        return [{ kk_runtime_reset_delegate(); return true }]
    case .gcAndMetadata:
        return [kk_runtime_reset_gc, { kk_runtime_reset_metadata(); return true }]
    case .gcAndFlow:
        return [kk_runtime_reset_gc, { kk_runtime_reset_flow(); return true }]
    case .gcAndThreadLocal:
        return [kk_runtime_reset_gc, { kk_runtime_reset_thread_local(); return true }]
    case .gcAndDelegate:
        return [kk_runtime_reset_gc, { kk_runtime_reset_delegate(); return true }]
    case .all:
        return [runtimeTryForceReset]
    }
}

private func acquireSemaphores(
    for lockSet: RuntimeLockSet,
    testName: String
) async throws -> [DispatchSemaphore] {
    try await acquireSemaphores(
        runtimeIsolationSemaphores(for: lockSet),
        testName: testName
    )
}

// Do not enqueue every blocked waiter onto a global concurrent pool. Each
// lock has one serial wait lane, so at most one worker per lock is blocked.
// A holder can still schedule its reset (and tests can schedule work) on the
// global pool while other isolation cases are queued.
private let runtimeWaitLanes: [ObjectIdentifier: DispatchQueue] = Dictionary(uniqueKeysWithValues:
    [gcSemaphore, metadataSemaphore, flowSemaphore, threadLocalSemaphore, delegateSemaphore]
        .enumerated().map { index, semaphore in
            (ObjectIdentifier(semaphore), DispatchQueue(label: "RuntimeTestIsolation.wait.\(index)", qos: .userInitiated))
        }
)
private let testSemaphoreWaitLane = DispatchQueue(label: "RuntimeTestIsolation.wait.test", qos: .userInitiated)

private func acquireSemaphores(
    _ semaphores: [DispatchSemaphore],
    testName: String,
    timeout: DispatchTimeInterval = runtimeIsolationLockWaitTimeout,
    testWaitLane: DispatchQueue? = nil
) async throws -> [DispatchSemaphore] {
    var acquired: [DispatchSemaphore] = []
    for semaphore in semaphores {
        let lane = testWaitLane ?? runtimeWaitLanes[ObjectIdentifier(semaphore)] ?? testSemaphoreWaitLane
        // Count time queued on the lane as part of the existing wait timeout.
        let deadline = DispatchTime.now() + timeout
        let succeeded = await withCheckedContinuation { continuation in
            lane.async {
                continuation.resume(returning: DispatchTime.now() < deadline
                    && semaphore.wait(timeout: deadline) == .success)
            }
        }
        guard succeeded else {
            releaseSemaphores(acquired)
            throw RuntimeIsolationLockTimeoutError(testName: testName)
        }
        acquired.append(semaphore)
    }
    return acquired
}

private func acquireSemaphoresBlocking(
    _ semaphores: [DispatchSemaphore],
    testName: String,
    timeout: DispatchTimeInterval = runtimeIsolationLockWaitTimeout
) throws -> [DispatchSemaphore] {
    var acquiredSemaphores: [DispatchSemaphore] = []

    for semaphore in semaphores {
        let waitResult = semaphore.wait(timeout: .now() + timeout)
        guard waitResult == .success else {
            releaseSemaphores(acquiredSemaphores)
            throw RuntimeIsolationLockTimeoutError(testName: testName)
        }
        acquiredSemaphores.append(semaphore)
    }

    return acquiredSemaphores
}

private func releaseSemaphores(_ semaphores: [DispatchSemaphore]) {
    for semaphore in semaphores.reversed() {
        semaphore.signal()
    }
}

private func resetRuntimeState(
    for lockSet: RuntimeLockSet,
    additional: @escaping @Sendable () -> Void
) async -> Bool {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            let resets = runtimeIsolationResetFunctions(for: lockSet)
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

@Test
func runtimeIsolationSemaphoreWaitRunsOffCooperativePool() async throws {
    let semaphore = DispatchSemaphore(value: 0)
    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.05) {
        semaphore.signal()
    }

    let acquired = try await acquireSemaphores(
        [semaphore],
        testName: "runtimeIsolationSemaphoreWaitRunsOffCooperativePool"
    )
    #expect(acquired.count == 1)
    releaseSemaphores(acquired)
}

@Test
func runtimeIsolationAsyncWaitersCannotBlockGlobalUnblockWork() async throws {
    let held = DispatchSemaphore(value: 0)
    let lane = DispatchQueue(label: "RuntimeTestIsolation.stress", qos: .userInitiated)
    try await withThrowingTaskGroup(of: Void.self) { group in
        for _ in 0 ..< 512 {
            group.addTask {
                let acquired = try await acquireSemaphores(
                    [held], testName: "async-wait-lane-stress", timeout: .seconds(3), testWaitLane: lane
                )
                releaseSemaphores(acquired)
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        DispatchQueue.global(qos: .userInitiated).async {
            held.signal()
        }
        try await group.waitForAll()
    }
}

@Test
func runtimeIsolationAsyncTimeoutReleasesPreviouslyAcquiredLocks() async {
    let available = DispatchSemaphore(value: 1)
    let held = DispatchSemaphore(value: 0)
    let lane = DispatchQueue(label: "RuntimeTestIsolation.timeout", qos: .userInitiated)
    do {
        let acquired = try await acquireSemaphores(
            [available, held], testName: "async-wait-lane-timeout", timeout: .milliseconds(50), testWaitLane: lane
        )
        releaseSemaphores(acquired)
        Issue.record("Expected the second lock to time out")
    } catch let error as RuntimeIsolationLockTimeoutError {
        #expect(error.testName == "async-wait-lane-timeout")
    } catch {
        Issue.record("Unexpected error: \(error)")
    }
    let remaining = (try? acquireSemaphoresBlocking(
        [available], testName: "async-wait-lane-postcondition", timeout: .nanoseconds(0)
    )) ?? []
    #expect(remaining.count == 1)
    releaseSemaphores(remaining)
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

/// A lock that stays held (never signaled) must surface a timeout by *throwing*,
/// not by aborting the process. Regression for the flaky
/// `RuntimeTestIsolationSupport` crash where a 30s contention timeout escalated
/// to a fatal `preconditionFailure` (SIGILL) that killed every in-flight test.
@Test
func runtimeIsolationLockAcquisitionTimesOutWithoutCrashing() throws {
    let heldForever = DispatchSemaphore(value: 0)
    #expect(throws: RuntimeIsolationLockTimeoutError.self) {
        _ = try acquireSemaphoresBlocking(
            [heldForever],
            testName: "timeout-regression",
            timeout: .milliseconds(50)
        )
    }
}

/// `RuntimeTestIsolationLease` must degrade to a *recorded issue* (non-fatal) on
/// a lock timeout, leaving the lease empty, instead of crashing the test binary.
@Test
func runtimeIsolationLeaseTimeoutIsNonFatal() {
    let heldForever = DispatchSemaphore(value: 0)
    var lease: RuntimeTestIsolationLease?
    withKnownIssue("isolation lock intentionally times out") {
        lease = RuntimeTestIsolationLease(
            semaphores: [heldForever],
            testName: "lease-timeout-regression",
            timeout: .milliseconds(50)
        )
    }
    #expect(lease?.isHoldingLocks == false)
    lease?.release()
}

/// Many contenders on a single-token lock must serialize (never overlap) and all
/// complete, proving acquire/release stays balanced with no leaked token.
@Test
func runtimeIsolationLockSerializesConcurrentContenders() async {
    let mutex = DispatchSemaphore(value: 1)
    let probe = RuntimeIsolationConcurrencyProbe()

    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<32 {
            group.addTask {
                guard let acquired = try? acquireSemaphoresBlocking(
                    [mutex],
                    testName: "serialize-regression",
                    timeout: .seconds(30)
                ) else {
                    Issue.record("unexpected isolation lock timeout")
                    return
                }
                #expect(probe.enter() == 1)
                probe.leave()
                releaseSemaphores(acquired)
            }
        }
    }

    #expect(probe.maxObserved == 1)
    // The single token is back (balanced release, no leak).
    let reacquired = (try? acquireSemaphoresBlocking(
        [mutex],
        testName: "serialize-regression-postcondition",
        timeout: .nanoseconds(0)
    )) ?? []
    #expect(reacquired.count == 1)
    releaseSemaphores(reacquired)
}

/// Scoped hold on the process-wide runtime isolation locks, for tests that
/// mutate global runtime state or observe file-global callback state.
final class RuntimeTestIsolationLease {
    private var acquiredSemaphores: [DispatchSemaphore] = []

    convenience init(lockSet: RuntimeLockSet) {
        self.init(
            semaphores: runtimeIsolationSemaphores(for: lockSet),
            testName: "RuntimeTestIsolationLease(\(lockSet))",
            timeout: runtimeIsolationLockWaitTimeout
        )
    }

    /// Designated initializer with injectable semaphores/timeout so the timeout
    /// path can be exercised deterministically by regression tests.
    init(
        semaphores: [DispatchSemaphore],
        testName: String,
        timeout: DispatchTimeInterval
    ) {
        do {
            acquiredSemaphores = try acquireSemaphoresBlocking(
                semaphores,
                testName: testName,
                timeout: timeout
            )
        } catch {
            // A timeout here is virtually always CPU starvation on the host, not
            // a real deadlock. Record a non-fatal issue instead of crashing: a
            // preconditionFailure aborts the entire test process with SIGILL,
            // taking down every other in-flight test and losing all results.
            Issue.record("Runtime test isolation lock timed out: \(error)")
            acquiredSemaphores = []
        }
    }

    /// Whether the lease successfully acquired its locks (false after a timeout).
    var isHoldingLocks: Bool { !acquiredSemaphores.isEmpty }

    func release() {
        for semaphore in acquiredSemaphores.reversed() {
            semaphore.signal()
        }
        acquiredSemaphores = []
    }

    deinit {
        release()
    }
}

/// Monotonic counters make launch/cancel assertions immune to stale signals
/// from prior tests while still supporting C-callable global entry points.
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
