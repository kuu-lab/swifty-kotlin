import Dispatch
import Foundation
@testable import Runtime
import Testing

// ThreadSafe container for test results in concurrent environments
class ThreadSafeInt: @unchecked Sendable {
    private var value: Int = 0
    private let lock = NSLock()

    func set(_ newValue: Int) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Int {
        lock.lock()
        let result = value
        lock.unlock()
        return result
    }
}

/// One-shot completion signal for work performed on background queues.
private final class ChannelTestSignal: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    private let description: String

    init(_ description: String) {
        self.description = description
    }

    func fulfill() {
        semaphore.signal()
    }

    func wait(timeout: TimeInterval, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(
            semaphore.wait(timeout: .now() + timeout) == .success,
            "\(description) should complete within \(timeout)s",
            sourceLocation: sourceLocation
        )
    }
}

private func waitForSignals(
    _ signals: [ChannelTestSignal],
    timeout: TimeInterval,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    for signal in signals {
        signal.wait(timeout: timeout, sourceLocation: sourceLocation)
    }
}

/// Receive helper: returns `(status, value)` using the out-of-band `outValue` slot.
private func channelReceivePair(_ handle: Int, _ continuation: Int = 0) -> (status: Int, value: Int) {
    var value = 0
    let status = kk_channel_receive(handle, continuation, &value)
    return (status, value)
}

private func channelReceiveValue(_ handle: Int, _ continuation: Int = 0) -> Int {
    channelReceivePair(handle, continuation).value
}

private func runtimeChannelHandle(_ raw: Int) -> RuntimeChannelHandle {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw) else {
        preconditionFailure("channel handle must be non-zero")
    }
    return Unmanaged<RuntimeChannelHandle>.fromOpaque(pointer).takeUnretainedValue()
}

private func waitForSuspendedWaiters(
    in channel: RuntimeChannelHandle,
    senders expectedSenders: Int = 0,
    receivers expectedReceivers: Int = 0,
    timeout: DispatchTimeInterval = .seconds(2)
) -> Bool {
    let deadline = DispatchTime.now() + timeout
    repeat {
        let counts = channel.suspendedWaiterCountsSnapshot()
        if counts.senders == expectedSenders, counts.receivers == expectedReceivers {
            return true
        }
        Thread.sleep(forTimeInterval: 0.001)
    } while DispatchTime.now() < deadline
    return false
}

private func waitForSuspendedWaiters(
    in rawChannel: Int,
    senders: Int = 0,
    receivers: Int = 0,
    timeout: DispatchTimeInterval = .seconds(2)
) -> Bool {
    waitForSuspendedWaiters(
        in: runtimeChannelHandle(rawChannel),
        senders: senders,
        receivers: receivers,
        timeout: timeout
    )
}

// MARK: - BUG-041 × channel blocking interaction

/// Shared rendezvous-channel handle for `runtime_test_channel_pending_launch_send`.
private final class ChannelPendingLaunchTestState: @unchecked Sendable {
    private let lock = NSLock()
    private var channelHandle = 0

    func setChannel(_ handle: Int) {
        lock.lock()
        channelHandle = handle
        lock.unlock()
    }

    func channel() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return channelHandle
    }
}

private let channelPendingLaunchTestState = ChannelPendingLaunchTestState()
private let channelPendingLaunchFunctionID = 9201
private typealias ChannelPendingLaunchEntry = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int

/// Launched body: send `42` into the shared rendezvous channel, then exit.
@_cdecl("runtime_test_channel_pending_launch_send")
func runtime_test_channel_pending_launch_send(
    _ continuation: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = 0
    let status = kk_channel_send(channelPendingLaunchTestState.channel(), 42, continuation)
    return kk_coroutine_state_exit(continuation, status)
}

@_cdecl("runtime_test_channel_nested_await_close")
func runtime_test_channel_nested_await_close(
    _ continuation: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    let channel = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    _ = __kk_channel_await_close(channel, outThrown)
    return kk_coroutine_state_exit(continuation, 0)
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeChannelTests {
    @Test func selectReceivePollsAndDrainsClosedBuffer() {
        let channel = kk_channel_create(1)
        #expect(__kk_channel_result_status(__kk_select_try_receive(channel)) == kChannelResultFailed)
        #expect(kk_channel_try_send(channel, 42) == kChannelResultSuccess)
        _ = kk_channel_close(channel)
        let token = __kk_select_try_receive(channel)
        #expect(__kk_channel_result_status(token) == kChannelResultSuccess)
        #expect(__kk_select_receive_value(token) == 42)
        #expect(__kk_channel_result_status(__kk_select_try_receive(channel)) == kChannelResultClosed)
        #expect(__kk_select_receive_value(__kk_select_try_receive(channel)) == runtimeNullSentinelInt)
    }

    @Test
    func selectReceiveResumesWaitingSender_rendezvousChannel() {
        let channel = kk_channel_create(0)
        let sent = ChannelTestSignal("selected send completes")
        let sendResult = ThreadSafeInt()
        DispatchQueue.global().async {
            sendResult.set(kk_channel_send(channel, 20, 0))
            sent.fulfill()
        }
        #expect(waitForSuspendedWaiters(in: channel, senders: 1))
        let token = __kk_select_try_receive(channel)
        #expect(__kk_select_receive_value(token) == 20)
        waitForSignals([sent], timeout: 2.0)
        #expect(sendResult.get() == kChannelResultSuccess)
        #expect(__kk_channel_result_status(__kk_select_try_receive(channel)) == kChannelResultFailed)
        _ = kk_channel_close(channel)
    }

    @Test
    func selectReceiveResumesWaitingSender_bufferedChannel() {
        let channel = kk_channel_create(1)
        #expect(kk_channel_try_send(channel, 10) == kChannelResultSuccess)
        let sent = ChannelTestSignal("selected send completes")
        let sendResult = ThreadSafeInt()
        DispatchQueue.global().async {
            sendResult.set(kk_channel_send(channel, 20, 0))
            sent.fulfill()
        }
        #expect(waitForSuspendedWaiters(in: channel, senders: 1))
        let token = __kk_select_try_receive(channel)
        #expect(__kk_select_receive_value(token) == 10)
        waitForSignals([sent], timeout: 2.0)
        #expect(sendResult.get() == kChannelResultSuccess)
        #expect(__kk_select_receive_value(__kk_select_try_receive(channel)) == 20)
        #expect(__kk_channel_result_status(__kk_select_try_receive(channel)) == kChannelResultFailed)
        _ = kk_channel_close(channel)
    }

    @Test func selectBuilderRestoresNestedRegistration() {
        let previous = __kk_select_builder_exchange(10)
        defer { _ = __kk_select_builder_exchange(previous) }
        #expect(__kk_select_builder_current() == 10)
        #expect(__kk_select_builder_exchange(20) == 10)
        #expect(__kk_select_builder_exchange(10) == 20)
        #expect(__kk_select_builder_exchange(runtimeNullSentinelInt) == 10)
        #expect(__kk_select_builder_current() == runtimeNullSentinelInt)
    }

    // KUU-2686: select clauses park consumable offers in the channel queues;
    // a send/receive claims them atomically through the select's single-shot
    // trySelect, so one rendezvous feeds exactly one clause.

    @Test func selectReceiveWaiterIsClaimedBySend() {
        let channel = kk_channel_create(0)
        let state = __kk_select_state_new()
        let clause = __kk_select_clause_new(state)

        // Nothing receivable yet: the poll parks a receive offer.
        #expect(__kk_channel_result_status(__kk_select_poll_receive(channel, clause)) == kChannelResultFailed)
        #expect(runtimeChannelHandle(channel).selectWaiterCountsSnapshot().receivers == 1)

        // A send claims the parked offer and deposits the element for the clause.
        #expect(kk_channel_try_send(channel, 42) == kChannelResultSuccess)
        #expect(runtimeChannelHandle(channel).selectWaiterCountsSnapshot().receivers == 0)
        #expect(__kk_select_selected_clause(state) == clause)

        // The clause's next poll materializes the committed outcome.
        let delivered = __kk_select_poll_receive(channel, clause)
        #expect(__kk_channel_result_status(delivered) == kChannelResultSuccess)
        #expect(__kk_channel_result_value_or_null(delivered) == 42)

        _ = __kk_select_state_finish(state)
        _ = kk_channel_close(channel)
    }

    @Test func selectSendWaiterIsClaimedByReceive() {
        let channel = kk_channel_create(0)
        let state = __kk_select_state_new()
        let clause = __kk_select_clause_new(state)

        // Empty rendezvous channel: the send poll parks an offer holding the element.
        #expect(__kk_select_poll_send(channel, clause, 42) == kChannelResultFailed)
        #expect(runtimeChannelHandle(channel).selectWaiterCountsSnapshot().senders == 1)

        // A receive claims the parked offer; the clause owns the selection.
        #expect(channelReceiveValue(channel) == 42)
        #expect(runtimeChannelHandle(channel).selectWaiterCountsSnapshot().senders == 0)
        #expect(__kk_select_selected_clause(state) == clause)
        #expect(__kk_select_poll_send(channel, clause, 42) == kChannelResultSuccess)

        _ = __kk_select_state_finish(state)
        _ = kk_channel_close(channel)
    }

    @Test func selectWaitersCompeteForOneRendezvous() {
        let channel = kk_channel_create(0)
        let stateA = __kk_select_state_new()
        let clauseA = __kk_select_clause_new(stateA)
        let stateB = __kk_select_state_new()
        let clauseB = __kk_select_clause_new(stateB)

        _ = __kk_select_poll_receive(channel, clauseA)
        _ = __kk_select_poll_receive(channel, clauseB)
        #expect(runtimeChannelHandle(channel).selectWaiterCountsSnapshot().receivers == 2)

        // One send resolves exactly one select — the oldest parked offer.
        #expect(kk_channel_try_send(channel, 7) == kChannelResultSuccess)
        #expect(__kk_select_selected_clause(stateA) == clauseA)
        #expect(__kk_select_selected_clause(stateB) == runtimeNullSentinelInt)
        #expect(__kk_channel_result_value_or_null(__kk_select_poll_receive(channel, clauseA)) == 7)

        // B stays pending and is served by the next send.
        #expect(__kk_channel_result_status(__kk_select_poll_receive(channel, clauseB)) == kChannelResultFailed)
        #expect(kk_channel_try_send(channel, 8) == kChannelResultSuccess)
        #expect(__kk_select_selected_clause(stateB) == clauseB)
        #expect(__kk_channel_result_value_or_null(__kk_select_poll_receive(channel, clauseB)) == 8)

        _ = __kk_select_state_finish(stateA)
        _ = __kk_select_state_finish(stateB)
        _ = kk_channel_close(channel)
    }

    @Test func selectSendOfferIsClaimedBySelectReceive() {
        let channel = kk_channel_create(0)
        let sendState = __kk_select_state_new()
        let sendClause = __kk_select_clause_new(sendState)
        let receiveState = __kk_select_state_new()
        let receiveClause = __kk_select_clause_new(receiveState)

        // One select parks a send offer; a peer select's receive poll claims
        // it atomically — the element moves select-to-select with no suspended
        // coroutine involved.
        #expect(__kk_select_poll_send(channel, sendClause, 42) == kChannelResultFailed)
        let received = __kk_select_poll_receive(channel, receiveClause)
        #expect(__kk_channel_result_status(received) == kChannelResultSuccess)
        #expect(__kk_channel_result_value_or_null(received) == 42)
        #expect(__kk_select_poll_send(channel, sendClause, 42) == kChannelResultSuccess)
        #expect(__kk_select_selected_clause(sendState) == sendClause)
        #expect(__kk_select_selected_clause(receiveState) == receiveClause)

        _ = __kk_select_state_finish(sendState)
        _ = __kk_select_state_finish(receiveState)
        _ = kk_channel_close(channel)
    }

    @Test func selectClausesShareOneAtomicDecision() {
        let state = __kk_select_state_new()
        let first = __kk_select_clause_new(state)
        let second = __kk_select_clause_new(state)

        // trySelect is single-shot: the first claim wins, a sibling clause
        // loses, and the winner's claim stays idempotent.
        #expect(__kk_select_try_select(first) == 1)
        #expect(__kk_select_try_select(second) == 0)
        #expect(__kk_select_try_select(first) == 1)
        #expect(__kk_select_selected_clause(state) == first)

        _ = __kk_select_state_finish(state)
    }

    @Test func selectFinishRemovesParkedWaiters() {
        let inbox = kk_channel_create(0)
        let outbox = kk_channel_create(0)
        let receiveState = __kk_select_state_new()
        let receiveClause = __kk_select_clause_new(receiveState)
        let sendState = __kk_select_state_new()
        let sendClause = __kk_select_clause_new(sendState)

        // Distinct channels so the two offers cannot rendezvous with each other.
        _ = __kk_select_poll_receive(inbox, receiveClause)
        _ = __kk_select_poll_send(outbox, sendClause, 9)
        #expect(runtimeChannelHandle(inbox).selectWaiterCountsSnapshot().receivers == 1)
        #expect(runtimeChannelHandle(outbox).selectWaiterCountsSnapshot().senders == 1)

        // Cancellation path: finishing the selects removes their offers so a
        // later rendezvous cannot consume them.
        _ = __kk_select_state_finish(receiveState)
        _ = __kk_select_state_finish(sendState)
        #expect(runtimeChannelHandle(inbox).selectWaiterCountsSnapshot().receivers == 0)
        #expect(runtimeChannelHandle(outbox).selectWaiterCountsSnapshot().senders == 0)
        #expect(kk_channel_try_send(inbox, 5) == kChannelResultFailed)
        #expect(__kk_channel_result_status(__kk_channel_try_receive(outbox)) == kChannelResultFailed)

        _ = kk_channel_close(inbox)
        _ = kk_channel_close(outbox)
    }

    @Test func selectWaiterIsResolvedByChannelClose() {
        let channel = kk_channel_create(0)
        let state = __kk_select_state_new()
        let clause = __kk_select_clause_new(state)

        _ = __kk_select_poll_receive(channel, clause)
        #expect(kk_channel_close(channel) == 1)

        // The close claims the parked offer: the clause is selected with a
        // closed outcome instead of staying pending.
        #expect(__kk_select_selected_clause(state) == clause)
        let delivered = __kk_select_poll_receive(channel, clause)
        #expect(__kk_channel_result_status(delivered) == kChannelResultClosed)

        _ = __kk_select_state_finish(state)
    }

    @Test func blockingSendReturnsBoxedResult() {
        let channel = kk_channel_create(1)
        let sent = __kk_channel_send_blocking(channel, 42)
        #expect(__kk_channel_result_status(sent) == kChannelResultSuccess)
        // Success carries upstream's `success(Unit)` holder, a real object.
        #expect(__kk_channel_result_value_or_null(sent) != 0)
        #expect(__kk_channel_result_value_or_null(sent) != runtimeNullSentinelInt)
        var thrown = 0
        #expect(__kk_channel_result_get_or_throw(sent, &thrown) != 0)
        #expect(thrown == 0)
        #expect(channelReceiveValue(channel) == 42)
        _ = kk_channel_close(channel)
        let rejected = __kk_channel_send_blocking(channel, 43)
        #expect(__kk_channel_result_status(rejected) == kChannelResultClosed)
        #expect(__kk_channel_result_value_or_null(rejected) == runtimeNullSentinelInt)
        _ = __kk_channel_result_get_or_throw(rejected, &thrown)
        #expect(thrown != 0)
    }

    @Test func blockingSendWaitsForBufferSpace() {
        let channel = kk_channel_create(1)
        #expect(kk_channel_send(channel, 41, 0) == kChannelResultSuccess)
        let result = ThreadSafeInt()
        let done = ChannelTestSignal("blocking send returns")
        DispatchQueue.global().async {
            result.set(__kk_channel_send_blocking(channel, 42))
            done.fulfill()
        }
        #expect(waitForSuspendedWaiters(in: channel, senders: 1))
        #expect(result.get() == 0)
        #expect(channelReceiveValue(channel) == 41)
        done.wait(timeout: 2)
        #expect(__kk_channel_result_status(result.get()) == kChannelResultSuccess)
        #expect(channelReceiveValue(channel) == 42)
        _ = kk_channel_close(channel)
    }

    @Test(arguments: [false, true])
    func awaitClosePreservesNestedProducerContext(scopeOverride: Bool) {
        let channel = kk_channel_create(0)
        _ = kk_channel_close(channel)
        let job = RuntimeJobHandle()
        job.producerChannel = channel
        let scope = RuntimeCoroutineScope()
        let activeScope = scopeOverride ? RuntimeCoroutineScope(isSupervisor: true) : scope
        let state = RuntimeContinuationState(functionID: 9401)
        state.scope = scope
        state.jobHandle = job
        let previousKey = RuntimeCoroutineScopeTaskKey.currentTaskKey
        let previousJob = RuntimeJobHandle.current
        let key = RuntimeCoroutineScopeTaskKey.installFreshKey()
        RuntimeContinuationState.installState(state, forTask: key)
        RuntimeCoroutineScope.installScope(activeScope, forTask: key)
        RuntimeJobHandle.current = job
        defer {
            RuntimeContinuationState.removeState(forTask: key)
            RuntimeCoroutineScope.removeScope(forTask: key)
            RuntimeCoroutineScopeTaskKey.installKey(previousKey)
            RuntimeJobHandle.current = previousJob
        }
        let continuation = kk_coroutine_continuation_new(9402)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, Int64(channel))
        var thrown = 0
        _ = kk_kxmini_run_blocking_with_cont(
            unsafeBitCast(runtime_test_channel_nested_await_close as ChannelPendingLaunchEntry, to: Int.self),
            continuation,
            &thrown
        )
        #expect((thrown != 0) == scopeOverride)
        #expect(RuntimeContinuationState.current === state)
        #expect(RuntimeCoroutineScope.current === activeScope)
        #expect(RuntimeJobHandle.current === job)
    }

    @Test func awaitCloseWaitsWithoutConsumingBufferedValues() {
        let handle = kk_channel_create(1)
        let channel = runtimeChannelHandle(handle)
        #expect(kk_channel_send(handle, 42, 0) == kChannelResultSuccess)
        let job = RuntimeJobHandle()
        job.producerChannel = handle
        let done = ChannelTestSignal("awaitClose returns")
        let thrown = ThreadSafeInt()
        DispatchQueue.global().async {
            RuntimeJobHandle.current = job
            defer { RuntimeJobHandle.current = nil }
            var exception = 0
            _ = __kk_channel_await_close(handle, &exception)
            thrown.set(exception)
            done.fulfill()
        }
        let deadline = DispatchTime.now() + .seconds(2)
        while !channel.hasAwaitCloseWaiter, DispatchTime.now() < deadline {
            Thread.sleep(forTimeInterval: 0.001)
        }
        #expect(channel.hasAwaitCloseWaiter)
        #expect(kk_channel_close(handle) == 1)
        done.wait(timeout: 2)
        #expect(thrown.get() == 0)
        #expect(channelReceivePair(handle).value == 42)
        #expect(!channel.hasAwaitCloseWaiter)
    }

    @Test func awaitCloseCancellationWakesWaiter() {
        let handle = kk_channel_create(0)
        let channel = runtimeChannelHandle(handle)
        let job = RuntimeJobHandle()
        job.producerChannel = handle
        let done = ChannelTestSignal("cancelled awaitClose returns")
        let thrown = ThreadSafeInt()
        DispatchQueue.global().async {
            RuntimeJobHandle.current = job
            defer { RuntimeJobHandle.current = nil }
            var exception = 0
            _ = __kk_channel_await_close(handle, &exception)
            thrown.set(exception)
            done.fulfill()
        }
        let deadline = DispatchTime.now() + .seconds(2)
        while !channel.hasAwaitCloseWaiter, DispatchTime.now() < deadline {
            Thread.sleep(forTimeInterval: 0.001)
        }
        #expect(channel.hasAwaitCloseWaiter)
        _ = job.cancel()
        done.wait(timeout: 2)
        #expect(kk_is_cancellation_exception(thrown.get()) == 1)
        #expect(!channel.hasAwaitCloseWaiter)
        _ = kk_channel_close(handle)
    }

    @Test func awaitCloseRejectsWrongContextAndRepeatedRegistration() {
        let handle = kk_channel_create(0)
        let job = RuntimeJobHandle()
        let previous = RuntimeJobHandle.current
        RuntimeJobHandle.current = job
        defer { RuntimeJobHandle.current = previous }
        var thrown = 0
        _ = __kk_channel_await_close(handle, &thrown)
        #expect(thrown != 0)
        job.producerChannel = handle
        _ = kk_channel_close(handle)
        _ = __kk_channel_await_close(handle, &thrown)
        #expect(thrown == 0)
        _ = __kk_channel_await_close(handle, &thrown)
        #expect(thrown != 0)
    }

    // MARK: - Rendezvous Channel (capacity == 0)

    @Test func rendezvousSendReceivePairing() {
        let channelHandle = kk_channel_create(0)
        #expect(channelHandle != 0)

        let expectation = ChannelTestSignal("receive completes")
        let sendDone = ChannelTestSignal("send completes")
        let receivedValue = ThreadSafeInt()
        let sendResult = ThreadSafeInt()

        // Receive on a background thread (will suspend until a sender pairs).
        DispatchQueue.global().async {
            receivedValue.set(channelReceiveValue(channelHandle, 0))
            expectation.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: channelHandle, receivers: 1),
            "receiver should be suspended before the sender starts"
        )

        // Send on the main thread -- should wake the receiver.
        DispatchQueue.global().async {
            sendResult.set(kk_channel_send(channelHandle, 42, 0))
            sendDone.fulfill()
        }

        waitForSignals([expectation, sendDone], timeout: 2.0)
        #expect(sendResult.get() == kChannelResultSuccess, "send should return success status")
        #expect(receivedValue.get() == 42, "receiver should get the sent value")

        _ = kk_channel_close(channelHandle)
    }

    @Test func rendezvousSenderSuspendsUntilReceiverArrives() {
        let channelHandle = kk_channel_create(0)

        let sendDone = ChannelTestSignal("send completes")
        let receiveDone = ChannelTestSignal("receive completes")
        let sendResult = ThreadSafeInt()
        let receivedValue = ThreadSafeInt()

        // Send on background thread -- no receiver yet, so it should suspend.
        DispatchQueue.global().async {
            sendResult.set(kk_channel_send(channelHandle, 99, 0))
            sendDone.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: channelHandle, senders: 1),
            "sender should be suspended before the receiver starts"
        )

        // Receive on the main thread -- should unblock the sender.
        DispatchQueue.global().async {
            receivedValue.set(channelReceiveValue(channelHandle, 0))
            receiveDone.fulfill()
        }

        waitForSignals([sendDone, receiveDone], timeout: 2.0)
        #expect(receivedValue.get() == 99)
        #expect(sendResult.get() == kChannelResultSuccess)

        _ = kk_channel_close(channelHandle)
    }

    // MARK: - Buffered Channel (capacity > 0)

    @Test func bufferedSendDoesNotBlockWhenBufferHasSpace() {
        let channelHandle = kk_channel_create(2)

        // Two sends should return immediately without any receiver.
        #expect(kk_channel_send(channelHandle, 10, 0) == kChannelResultSuccess)
        #expect(kk_channel_send(channelHandle, 20, 0) == kChannelResultSuccess)

        #expect(channelReceiveValue(channelHandle, 0) == 10)
        #expect(channelReceiveValue(channelHandle, 0) == 20)

        _ = kk_channel_close(channelHandle)
    }

    @Test func bufferedSendSuspendsWhenFull() {
        let channelHandle = kk_channel_create(1)

        // First send fills the buffer.
        #expect(kk_channel_send(channelHandle, 1, 0) == kChannelResultSuccess)

        let sendDone = ChannelTestSignal("second send completes")
        let secondSendResult = ThreadSafeInt()

        // Second send should suspend (backpressure).
        DispatchQueue.global().async {
            secondSendResult.set(kk_channel_send(channelHandle, 2, 0))
            sendDone.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: channelHandle, senders: 1),
            "second sender should be suspended while the buffer is full"
        )

        // Receive the first item -- should free buffer space and wake the sender.
        #expect(channelReceiveValue(channelHandle, 0) == 1)

        waitForSignals([sendDone], timeout: 2.0)
        #expect(secondSendResult.get() == kChannelResultSuccess, "suspended sender should complete after space opens")

        // The second value should now be in the buffer.
        #expect(channelReceiveValue(channelHandle, 0) == 2)

        _ = kk_channel_close(channelHandle)
    }

    @Test func bufferedChannelPreservesFIFOOrder() {
        let channelHandle = kk_channel_create(4)

        for i in 1 ... 4 {
            #expect(kk_channel_send(channelHandle, i, 0) == kChannelResultSuccess)
        }

        for i in 1 ... 4 {
            #expect(channelReceiveValue(channelHandle, 0) == i, "FIFO order violated at index \(i)")
        }

        _ = kk_channel_close(channelHandle)
    }

    // MARK: - Close Semantics

    @Test func closeWakesSuspendedReceiverWithSentinel() {
        let channelHandle = kk_channel_create(0)

        let receiveDone = ChannelTestSignal("receive wakes on close")
        let receivedValue = ThreadSafeInt()

        DispatchQueue.global().async {
            receivedValue.set(channelReceivePair(channelHandle, 0).status)
            receiveDone.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: channelHandle, receivers: 1),
            "receiver should be suspended before the channel closes"
        )

        _ = kk_channel_close(channelHandle)

        waitForSignals([receiveDone], timeout: 2.0)
        #expect(
            kk_channel_is_closed_token(receivedValue.get()) == 1,
            "Receiver should get closed status when channel closes with empty buffer"
        )
    }

    @Test func closeWakesSuspendedSenderWithSentinel() {
        let channelHandle = kk_channel_create(0)

        let sendDone = ChannelTestSignal("send wakes on close")
        let sendResult = ThreadSafeInt()

        DispatchQueue.global().async {
            sendResult.set(kk_channel_send(channelHandle, 77, 0))
            sendDone.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: channelHandle, senders: 1),
            "sender should be suspended before the channel closes"
        )

        _ = kk_channel_close(channelHandle)

        waitForSignals([sendDone], timeout: 2.0)
        #expect(
            kk_channel_is_closed_token(sendResult.get()) == 1,
            "Sender should get the closed sentinel when channel closes"
        )
    }

    @Test func sendOnClosedChannelReturnsSentinel() {
        let channelHandle = kk_channel_create(1)
        _ = kk_channel_close(channelHandle)

        let result = kk_channel_send(channelHandle, 42, 0)
        #expect(kk_channel_is_closed_token(result) == 1)
    }

    @Test func receiveOnClosedEmptyChannelReturnsSentinel() {
        let channelHandle = kk_channel_create(1)
        _ = kk_channel_close(channelHandle)

        let result = channelReceivePair(channelHandle, 0).status
        #expect(kk_channel_is_closed_token(result) == 1)
    }

    @Test func receiveAfterCloseDrainsBufferFirst() {
        let channelHandle = kk_channel_create(3)

        #expect(kk_channel_send(channelHandle, 10, 0) == kChannelResultSuccess)
        #expect(kk_channel_send(channelHandle, 20, 0) == kChannelResultSuccess)

        _ = kk_channel_close(channelHandle)

        // Buffered values should still be receivable after close.
        #expect(channelReceiveValue(channelHandle, 0) == 10)
        #expect(channelReceiveValue(channelHandle, 0) == 20)

        // Now the buffer is drained -- should get closed status.
        let result = channelReceivePair(channelHandle, 0).status
        #expect(kk_channel_is_closed_token(result) == 1)
    }

    // MARK: - Closed Token Helper

    @Test func isClosedTokenDistinguishesStatusCodes() {
        #expect(kk_channel_is_closed_token(kChannelResultSuccess) == 0, "success is not a failure status")
        #expect(kk_channel_is_closed_token(kChannelResultClosed) == 1, "closed is a failure status")
        #expect(kk_channel_is_closed_token(kChannelResultCancelled) == 1, "cancelled is a failure status")
    }

    @Test func trySendReportsFailureWithoutSuspending() {
        let channelHandle = kk_channel_create(1)

        #expect(kk_channel_try_send(channelHandle, 10) == kChannelResultSuccess)
        #expect(kk_channel_try_send(channelHandle, 20) == kChannelResultFailed)
        #expect(kk_channel_is_closed_token(kChannelResultFailed) == 0)

        #expect(channelReceiveValue(channelHandle, 0) == 10)
        #expect(kk_channel_try_send(channelHandle, 20) == kChannelResultSuccess)
        #expect(channelReceiveValue(channelHandle, 0) == 20)

        _ = kk_channel_close(channelHandle)
        #expect(kk_channel_try_send(channelHandle, 30) == kChannelResultClosed)
    }

    @Test func sendAndReceiveLongMinValue() {
        let ch = kk_channel_create(1)
        #expect(kk_channel_send(ch, Int.min, 0) == kChannelResultSuccess)
        #expect(channelReceiveValue(ch, 0) == Int.min, "Long.MIN_VALUE must round-trip through the channel")
        _ = kk_channel_close(ch)
    }

    /// End-to-end test: `kk_channel_is_closed_token` returns 1 only after close
    /// *and* buffer drain through the full runtime -> ABI boundary path.
    @Test func isClosedTokenEndToEndCloseThenDrain() {
        let ch = kk_channel_create(2)

        _ = kk_channel_send(ch, 100, 0)
        _ = kk_channel_send(ch, 200, 0)
        _ = kk_channel_close(ch)

        // Drain buffered values -- these should succeed with real payloads.
        let pair1 = channelReceivePair(ch, 0)
        #expect(kk_channel_is_closed_token(pair1.status) == 0,
                "Buffered value after close must not be identified as failure")
        #expect(pair1.value == 100)

        let pair2 = channelReceivePair(ch, 0)
        #expect(kk_channel_is_closed_token(pair2.status) == 0,
                "Buffered value after close must not be identified as failure")
        #expect(pair2.value == 200)

        // Buffer is now drained -- receive should return closed status.
        let pair3 = channelReceivePair(ch, 0)
        #expect(kk_channel_is_closed_token(pair3.status) == 1,
                "Receive after close+drain must return closed status")

        // send on a closed channel should also return closed status.
        let sendStatus = kk_channel_send(ch, 999, 0)
        #expect(kk_channel_is_closed_token(sendStatus) == 1,
                "Send on closed channel must return closed status")
    }

    // MARK: - Race Condition: Sender Woken by Receiver, Then Close

    /// Verify that a suspended sender reports success when a receiver accepts
    /// its value, even if close() races concurrently.  Before the delivered-flag
    /// fix this would incorrectly return kChannelClosedSentinel.
    @Test func senderReportsSuccessWhenReceiverAcceptsThenCloseRaces() {
        for _ in 0 ..< 20 {
            let ch = kk_channel_create(0) // rendezvous

            let sendDone = ChannelTestSignal("send completes")
            let receiveDone = ChannelTestSignal("receive completes")
            let sendResult = ThreadSafeInt()
            let receivedValue = ThreadSafeInt()

            // Sender suspends on rendezvous channel.
            DispatchQueue.global().async {
                sendResult.set(kk_channel_send(ch, 77, 0))
                sendDone.fulfill()
            }
            #expect(
                waitForSuspendedWaiters(in: ch, senders: 1),
                "sender should be suspended before the receiver starts"
            )

            // Receiver accepts the value -- sender should see success.
            DispatchQueue.global().async {
                receivedValue.set(channelReceiveValue(ch, 0))
                receiveDone.fulfill()
            }

            waitForSignals([receiveDone], timeout: 2.0)
            #expect(receivedValue.get() == 77)

            // Close immediately after receive to create the race window.
            _ = kk_channel_close(ch)

            waitForSignals([sendDone], timeout: 2.0)
            #expect(sendResult.get() == kChannelResultSuccess,
                    "Sender must report success when receiver accepted, even if close() races")
            #expect(kk_channel_is_closed_token(sendResult.get()) == 0,
                    "Send result must NOT be a failure status when receiver accepted the value")
        }
    }

    // MARK: - Backpressure with Multiple Senders

    @Test func multipleSendersBlockAndResumeInOrder() {
        let channelHandle = kk_channel_create(1)

        // Fill the single-slot buffer.
        #expect(kk_channel_send(channelHandle, 1, 0) == kChannelResultSuccess)

        let send2Done = ChannelTestSignal("sender 2 completes")
        let send3Done = ChannelTestSignal("sender 3 completes")

        // Two more senders should both suspend.
        DispatchQueue.global().async {
            _ = kk_channel_send(channelHandle, 2, 0)
            send2Done.fulfill()
        }
        #expect(
            waitForSuspendedWaiters(in: channelHandle, senders: 1),
            "sender 2 should be first in the suspended queue"
        )
        DispatchQueue.global().async {
            _ = kk_channel_send(channelHandle, 3, 0)
            send3Done.fulfill()
        }
        #expect(
            waitForSuspendedWaiters(in: channelHandle, senders: 2),
            "both senders should be queued before receiving"
        )

        // Receive all three values in FIFO order.
        #expect(channelReceiveValue(channelHandle, 0) == 1)
        #expect(channelReceiveValue(channelHandle, 0) == 2)
        #expect(channelReceiveValue(channelHandle, 0) == 3)

        waitForSignals([send2Done, send3Done], timeout: 2.0)

        _ = kk_channel_close(channelHandle)
    }

    // MARK: - Multiple Receivers

    @Test func multipleReceiversBlockAndEachGetsOneValue() {
        let channelHandle = kk_channel_create(0)

        let recv1Done = ChannelTestSignal("receiver 1 completes")
        let recv2Done = ChannelTestSignal("receiver 2 completes")
        let received1 = ThreadSafeInt()
        let received2 = ThreadSafeInt()

        DispatchQueue.global().async {
            received1.set(channelReceiveValue(channelHandle, 0))
            recv1Done.fulfill()
        }
        #expect(
            waitForSuspendedWaiters(in: channelHandle, receivers: 1),
            "receiver 1 should be first in the suspended queue"
        )
        DispatchQueue.global().async {
            received2.set(channelReceiveValue(channelHandle, 0))
            recv2Done.fulfill()
        }
        #expect(
            waitForSuspendedWaiters(in: channelHandle, receivers: 2),
            "both receivers should be queued before sending"
        )

        // Send two values -- each receiver gets one.
        _ = kk_channel_send(channelHandle, 10, 0)
        _ = kk_channel_send(channelHandle, 20, 0)

        waitForSignals([recv1Done, recv2Done], timeout: 2.0)

        let values = Set([received1.get(), received2.get()])
        #expect(values == Set([10, 20]), "Each receiver should get exactly one distinct value")

        _ = kk_channel_close(channelHandle)
    }

    // MARK: - close() Returns Boolean (Kotlin Semantics)

    @Test func closeReturnsTrueOnFirstCloseFalseOnSubsequent() {
        let ch = kk_channel_create(1)

        // First close should return 1 (true).
        let firstClose = kk_channel_close(ch)
        #expect(firstClose == 1, "First close() should return 1 (true)")

        // Second close should return 0 (false) -- already closed.
        let secondClose = kk_channel_close(ch)
        #expect(secondClose == 0, "Second close() should return 0 (false)")

        // Third close should also return 0 (false).
        let thirdClose = kk_channel_close(ch)
        #expect(thirdClose == 0, "Subsequent close() should return 0 (false)")
    }

    // MARK: - Cancellation-Aware Send/Receive

    @Test func sendWithCancelledContinuationReturnsSentinel() {
        let ch = kk_channel_create(0) // rendezvous -- send would block

        // Create a job handle and cancel it, then create a continuation linked to it.
        let job = RuntimeJobHandle()
        let contState = RuntimeContinuationState(functionID: 999)
        contState.jobHandle = job
        job.continuationState = contState

        _ = job.cancel()

        let contPtr = Unmanaged.passRetained(contState).toOpaque()
        let contInt = Int(bitPattern: contPtr)

        // Send with the cancelled continuation should return the sentinel immediately
        // without blocking (even though no receiver is waiting).
        let result = kk_channel_send(ch, 42, contInt)
        #expect(kk_channel_is_closed_token(result) == 1,
                "send() with cancelled continuation should return the closed sentinel")

        Unmanaged<RuntimeContinuationState>.fromOpaque(contPtr).release()
        _ = kk_channel_close(ch)
    }

    @Test func receiveWithCancelledContinuationReturnsSentinel() {
        let ch = kk_channel_create(0) // rendezvous -- receive would block

        // Create a job handle and cancel it, then create a continuation linked to it.
        let job = RuntimeJobHandle()
        let contState = RuntimeContinuationState(functionID: 999)
        contState.jobHandle = job
        job.continuationState = contState

        _ = job.cancel()

        let contPtr = Unmanaged.passRetained(contState).toOpaque()
        let contInt = Int(bitPattern: contPtr)

        // Receive with the cancelled continuation should return the sentinel immediately
        // without blocking (even though no sender is waiting).
        let result = channelReceivePair(ch, contInt).status
        #expect(kk_channel_is_closed_token(result) == 1,
                "receive() with cancelled continuation should return failure status")

        Unmanaged<RuntimeContinuationState>.fromOpaque(contPtr).release()
        _ = kk_channel_close(ch)
    }

    @Test func sendWithZeroContinuationStillWorks() {
        // Verify backward compatibility: continuation == 0 means no cancellation check.
        let ch = kk_channel_create(1) // buffered -- send won't block

        let result = kk_channel_send(ch, 42, 0)
        #expect(result == kChannelResultSuccess, "send() with zero continuation should succeed normally")

        let received = channelReceiveValue(ch, 0)
        #expect(received == 42)

        _ = kk_channel_close(ch)
    }

    // MARK: - CORO-001: Post-Wakeup Cancellation Semantics

    /// Once a rendezvous send is matched with a receiver, the send result should
    /// report success even if cancellation races with the wakeup.
    ///
    /// Since suspendable `Channel.send` (KUU-2162), `kk_channel_send` with a live
    /// continuation parks instead of blocking: the call returns
    /// `COROUTINE_SUSPENDED` and the outcome is delivered through the
    /// continuation. The delivered result is consumed the way the resumed
    /// coroutine's entry loop would consume it.
    @Test func sendWithCancellationDuringSuspensionSucceedsAfterDelivery() {
        let channel = kk_channel_create(0)
        defer { _ = kk_channel_close(channel) }
        let done = ChannelTestSignal("matched send returns")
        let result = ThreadSafeInt()
        let job = RuntimeJobHandle()
        let state = RuntimeContinuationState(functionID: 999)
        state.jobHandle = job
        job.continuationState = state
        let pointer = Unmanaged.passRetained(state).toOpaque()
        defer { Unmanaged<RuntimeContinuationState>.fromOpaque(pointer).release() }
        let continuation = Int(bitPattern: pointer)
        DispatchQueue.global().async {
            result.set(kk_channel_send(channel, 42, continuation))
            done.fulfill()
        }
        #expect(waitForSuspendedWaiters(in: channel, senders: 1))
        done.wait(timeout: 2)
        #expect(
            result.get() == Int(bitPattern: kk_coroutine_suspended()),
            "a send that must wait parks the continuation and returns COROUTINE_SUSPENDED"
        )
        // Match first; cancellation must not remove a value already delivered.
        var value = 0
        #expect(runtimeChannelHandle(channel).tryReceive(outValue: &value) == .success)
        // The parked sender's coroutine consumes the delivered result on
        // resume; a cancellation arriving afterwards must not retract it.
        state.consumeCancellableDelivery()
        _ = job.cancel()
        #expect(value == 42)
        #expect(Int(state.completion) == kChannelResultSuccess)
        #expect(state.takeThrownException() == 0)
    }

    /// A match committed under the channel lock precedes later cancellation.
    @Test func receiveWithCancellationDuringSuspensionSucceedsAfterDelivery() {
        let channel = kk_channel_create(0)
        defer { _ = kk_channel_close(channel) }
        let done = ChannelTestSignal("matched receive completes")
        let value = ThreadSafeInt()
        let status = ThreadSafeInt()
        let job = RuntimeJobHandle()
        let state = RuntimeContinuationState(functionID: 999)
        state.jobHandle = job
        job.continuationState = state
        let pointer = Unmanaged.passRetained(state).toOpaque()
        defer { Unmanaged<RuntimeContinuationState>.fromOpaque(pointer).release() }
        let continuation = Int(bitPattern: pointer)
        DispatchQueue.global().async {
            let result = channelReceivePair(channel, continuation)
            value.set(result.value)
            status.set(result.status)
            done.fulfill()
        }
        #expect(waitForSuspendedWaiters(in: channel, receivers: 1))
        #expect(runtimeChannelHandle(channel).trySend(99) == .success)
        _ = job.cancel()
        done.wait(timeout: 2)
        #expect(value.get() == 99)
        #expect(status.get() == kChannelResultSuccess)
    }

    // MARK: - CORO-001: Buffer Overflow Strategy Tests

    /// Test DROP_OLDEST buffer overflow strategy
    @Test func bufferOverflowDropOldest() {
        // Create a channel with DROP_OLDEST strategy
        let ch = RuntimeChannelHandle(capacity: 2, bufferOverflow: .dropOldest)

        // Fill the buffer
        #expect(ch.send(1) == .success)
        #expect(ch.send(2) == .success)

        // Send one more - should drop oldest (1) and add new one (3)
        #expect(ch.send(3) == .success)

        // Buffer should now contain [2, 3]
        #expect(ch.receive().value == 2)
        #expect(ch.receive().value == 3)
    }

    /// Test DROP_LATEST buffer overflow strategy
    @Test func bufferOverflowDropLatest() {
        // Create a channel with DROP_LATEST strategy
        let ch = RuntimeChannelHandle(capacity: 2, bufferOverflow: .dropLatest)

        // Fill the buffer
        #expect(ch.send(1) == .success)
        #expect(ch.send(2) == .success)

        // Send one more - should be dropped, buffer remains [1, 2]
        #expect(ch.send(3) == .success)

        // Buffer should still contain [1, 2]
        #expect(ch.receive().value == 1)
        #expect(ch.receive().value == 2)
    }

    /// Test SUSPEND buffer overflow strategy (default behavior)
    @Test func bufferOverflowSuspendBlocks() {
        let ch = RuntimeChannelHandle(capacity: 1, bufferOverflow: .suspend)

        // Fill the buffer
        #expect(ch.send(1) == .success)

        let sendDone = ChannelTestSignal("second send completes")
        let sendResult = ThreadSafeInt()

        // Second send should suspend
        DispatchQueue.global().async {
            sendResult.set(ch.send(2).rawValue)
            sendDone.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: ch, senders: 1),
            "sender should be suspended while the buffer is full"
        )

        // Receive to free up space
        #expect(ch.receive().value == 1)

        waitForSignals([sendDone], timeout: 2.0)
        #expect(sendResult.get() == ChannelOperationStatus.success.rawValue)
    }

    @Test func cancelAllWaitersWakesSuspendedSenders() {
        let ch = RuntimeChannelHandle(capacity: 0) // rendezvous

        let sendDone = ChannelTestSignal("send wakes on cancel")
        let sendResult = ThreadSafeInt()

        DispatchQueue.global().async {
            sendResult.set(ch.send(42).rawValue)
            sendDone.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: ch, senders: 1),
            "sender should be suspended before waiters are cancelled"
        )

        // Cancel all waiters.
        ch.cancelAllWaiters()

        waitForSignals([sendDone], timeout: 2.0)
        #expect(
            kk_channel_is_closed_token(sendResult.get()) == 1,
            "Cancelled sender should get failure status"
        )
    }

    // MARK: - CORO-004: Continuation Model Tests

    /// Test that continuation-based suspension works correctly
    @Test func continuationBasedSend() {
        // This test would require codegen support to fully test the continuation model
        // For now, we test that the fallback to semaphore still works
        let ch = kk_channel_create(0) // rendezvous

        let sendDone = ChannelTestSignal("send completes")
        let receiveDone = ChannelTestSignal("receive completes")
        let sendResult = ThreadSafeInt()
        let receivedValue = ThreadSafeInt()

        DispatchQueue.global().async {
            sendResult.set(kk_channel_send(ch, 42, 0)) // no continuation - fallback to semaphore
            sendDone.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: ch, senders: 1),
            "sender should be suspended before the receiver starts"
        )

        DispatchQueue.global().async {
            receivedValue.set(channelReceiveValue(ch, 0))
            receiveDone.fulfill()
        }

        waitForSignals([sendDone, receiveDone], timeout: 2.0)
        #expect(receivedValue.get() == 42)
        #expect(sendResult.get() == kChannelResultSuccess)

        _ = kk_channel_close(ch)
    }

    /// Test that the resume methods work correctly
    @Test func resumeMethodsWork() {
        let ch = RuntimeChannelHandle(capacity: 0)

        // Test that resume methods don't crash and handle nil resumeClosure gracefully
        let sender = SuspendedSender(semaphore: DispatchSemaphore(value: 0), continuation: 0, value: 42)
        let receiver = SuspendedReceiver(semaphore: DispatchSemaphore(value: 0))

        // These should not crash and should fall back to semaphore
        ch.resumeSender(sender)
        ch.resumeReceiver(receiver)

        // Test with resume closure
        let resumeExpectation = ChannelTestSignal("resume closure called")
        let senderWithClosure = SuspendedSender(semaphore: DispatchSemaphore(value: 0), continuation: 0, value: 42)
        senderWithClosure.resumeClosure = {
            resumeExpectation.fulfill()
        }

        ch.resumeSender(senderWithClosure)
        waitForSignals([resumeExpectation], timeout: 1.0)
    }

    @Test func cancelAllWaitersWakesSuspendedReceivers() {
        let ch = RuntimeChannelHandle(capacity: 0) // rendezvous

        let recvDone = ChannelTestSignal("receive wakes on cancel")
        let recvResult = ThreadSafeInt()

        DispatchQueue.global().async {
            recvResult.set(ch.receive().status.rawValue)
            recvDone.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: ch, receivers: 1),
            "receiver should be suspended before waiters are cancelled"
        )

        // Cancel all waiters.
        ch.cancelAllWaiters()

        waitForSignals([recvDone], timeout: 2.0)
        #expect(
            kk_channel_is_closed_token(recvResult.get()) == 1,
            "Cancelled receiver should get failure status"
        )
    }

    /// BUG-041 deferred `launch{}` must be flushed before channel receive blocks.
    ///
    /// Reproduces the channel_basic.kt hang (diff run exit 124): inside an active
    /// coroutine burst, `launch { send }` is queued in RuntimePendingLaunchQueue
    /// and never dispatched until the burst yields. Channel receive is still a
    /// blocking semaphore wait (not a true suspend point), so without an explicit
    /// flush before `wait()` the receiver deadlocks forever.
    @Test func receiveFlushesPendingLaunchBeforeBlocking() {
        let channel = kk_channel_create(0)
        channelPendingLaunchTestState.setChannel(channel)

        RuntimeCoroutineBurstDepth.enter()
        defer {
            RuntimeCoroutineBurstDepth.exit()
            RuntimePendingLaunchQueue.flush()
        }

        let entryRaw = unsafeBitCast(
            runtime_test_channel_pending_launch_send as ChannelPendingLaunchEntry,
            to: Int.self
        )
        let job = kk_kxmini_launch(entryRaw, channelPendingLaunchFunctionID)
        #expect(job != 0, "launch should return a job handle")

        var value = 0
        let status = kk_channel_receive(channel, 0, &value)
        #expect(status == kChannelResultSuccess, "receive should complete after flushing the pending sender")
        #expect(value == 42)
        #expect(kk_job_join(job, 0) == kChannelResultSuccess)
    }

    // MARK: - KUU-1404: outThrown exception surface

    /// Decode a thrown-channel pointer into its runtime throwable box.
    private func thrownBox(_ raw: Int) -> RuntimeThrowableBox? {
        guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else {
            return nil
        }
        return Unmanaged<RuntimeThrowableBox>.fromOpaque(ptr).takeUnretainedValue()
    }

    @Test func receiveOnClosedDrainedChannelReportsThrownClosedReceiveChannelException() {
        let ch = kk_channel_create(2)
        #expect(kk_channel_send(ch, 7, 0) == kChannelResultSuccess)
        _ = kk_channel_close(ch)

        // Buffered value still drains normally with no thrown object.
        var value = 0
        var thrown = -1
        #expect(kk_channel_receive(ch, 0, &value, &thrown) == kChannelResultSuccess)
        #expect(value == 7)
        #expect(thrown == 0, "successful receive must not write a thrown object")

        // Closed + drained -> .closed status plus a typed
        // ClosedReceiveChannelException in outThrown (KUU-1404).
        let status = kk_channel_receive(ch, 0, &value, &thrown)
        #expect(status == kChannelResultClosed)
        let box = thrownBox(thrown)
        #expect(
            box?.exceptionFQName == "kotlinx.coroutines.channels.ClosedReceiveChannelException",
            "closed receive must throw ClosedReceiveChannelException"
        )
        // JVM kotlinx-coroutines: ClosedReceiveChannelException extends
        // java.util.NoSuchElementException (kotlin.NoSuchElementException).
        #expect(
            box?.exceptionHierarchyFQNames.contains("kotlin.NoSuchElementException") == true,
            "ClosedReceiveChannelException must be catchable as NoSuchElementException"
        )
        #expect(
            box?.exceptionHierarchyFQNames.contains("kotlin.IllegalStateException") == false,
            "ClosedReceiveChannelException must NOT be an IllegalStateException (JVM parity)"
        )
        #expect(kk_throwable_is_cancellation(thrown) == 0)
    }

    @Test func receiveOnCancelledChannelReportsThrownCancellationException() {
        let ch = kk_channel_create(1)
        #expect(__kk_channel_cancel(ch) == 1)

        var value = 0
        var thrown = 0
        let status = kk_channel_receive(ch, 0, &value, &thrown)
        #expect(status == kChannelResultCancelled)
        #expect(kk_throwable_is_cancellation(thrown) == 1,
                "cancelled receive must throw a CancellationException")
    }

    @Test func cancelDiscardsBufferedElementsBeforeReceive() {
        let ch = kk_channel_create(4)
        #expect(kk_channel_send(ch, 9, 0) == kChannelResultSuccess)
        #expect(__kk_channel_cancel(ch) == 1)

        var value = -1
        var thrown = 0
        let status = kk_channel_receive(ch, 0, &value, &thrown)
        #expect(status == kChannelResultCancelled,
                "cancel discards buffered elements instead of draining them")
        #expect(kk_throwable_is_cancellation(thrown) == 1)
    }

    @Test func sendOnClosedChannelReportsThrownClosedSendChannelException() {
        let ch = kk_channel_create(1)
        _ = kk_channel_close(ch)

        var thrown = 0
        let status = kk_channel_send(ch, 42, 0, &thrown)
        #expect(status == kChannelResultClosed)
        let box = thrownBox(thrown)
        #expect(
            box?.exceptionFQName == "kotlinx.coroutines.channels.ClosedSendChannelException",
            "closed send must throw ClosedSendChannelException"
        )
    }

    @Test func sendOnCancelledChannelReportsThrownCancellationException() {
        let ch = kk_channel_create(1)
        #expect(__kk_channel_cancel(ch) == 1)

        var thrown = 0
        let status = kk_channel_send(ch, 42, 0, &thrown)
        #expect(status == kChannelResultCancelled)
        #expect(kk_throwable_is_cancellation(thrown) == 1)
    }

    @Test func cancelReturnsTrueOnlyOnFirstCall() {
        let ch = kk_channel_create(1)
        #expect(__kk_channel_cancel(ch) == 1, "first cancel() should report the state change")
        #expect(__kk_channel_cancel(ch) == 0, "second cancel() is a no-op")

        // close() on an already-cancelled channel reports false (already closed).
        #expect(kk_channel_close(ch) == 0)

        // And vice versa: cancel() on a closed channel reports false.
        let ch2 = kk_channel_create(1)
        _ = kk_channel_close(ch2)
        #expect(__kk_channel_cancel(ch2) == 0)
    }

    @Test func cancelWakesSuspendedReceiverWithCancelledStatus() {
        let ch = kk_channel_create(0) // rendezvous: receiver suspends waiting for a sender

        let receiveDone = ChannelTestSignal("receive wakes on cancel")
        let receiveResult = ThreadSafeInt()
        let receiveThrown = ThreadSafeInt()

        DispatchQueue.global().async {
            var value = 0
            var thrown = 0
            receiveResult.set(kk_channel_receive(ch, 0, &value, &thrown))
            receiveThrown.set(thrown)
            receiveDone.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: ch, receivers: 1),
            "receiver should be suspended before cancel"
        )

        #expect(__kk_channel_cancel(ch) == 1)

        waitForSignals([receiveDone], timeout: 2.0)
        #expect(receiveResult.get() == kChannelResultCancelled,
                "suspended receiver must report cancelled after cancel()")
        #expect(kk_throwable_is_cancellation(receiveThrown.get()) == 1)
    }

    @Test func cancelWakesSuspendedSenderWithCancelledStatus() {
        let ch = kk_channel_create(1)
        #expect(kk_channel_send(ch, 1, 0) == kChannelResultSuccess) // fill buffer

        let sendDone = ChannelTestSignal("send wakes on cancel")
        let sendResult = ThreadSafeInt()
        let sendThrown = ThreadSafeInt()

        DispatchQueue.global().async {
            var thrown = 0
            sendResult.set(kk_channel_send(ch, 77, 0, &thrown))
            sendThrown.set(thrown)
            sendDone.fulfill()
        }

        #expect(
            waitForSuspendedWaiters(in: ch, senders: 1),
            "sender should be suspended on the full buffer before cancel"
        )

        #expect(__kk_channel_cancel(ch) == 1)

        waitForSignals([sendDone], timeout: 2.0)
        #expect(sendResult.get() == kChannelResultCancelled,
                "suspended sender must report cancelled after cancel()")
        #expect(kk_throwable_is_cancellation(sendThrown.get()) == 1)
    }

    // MARK: - Close cause / isEmpty / cancel (KSP-1571)

    /// `__kk_channel_close_cause` retains the `Throwable` handle of the first
    /// successful close so Kotlin-side `ChannelResult.exceptionOrNull()` can
    /// surface it; a second close is a no-op and cannot overwrite the cause.
    @Test func closeWithCauseRetainsFirstCause() {
        let channel = kk_channel_create(1)
        #expect(kk_channel_close_cause(channel) == 0)

        let firstCause = 0x7ABC
        #expect(kk_channel_close_cause(channel, firstCause) == 1)
        #expect(kk_channel_close_cause(channel) == firstCause)

        // Already closed: the second close fails and the cause is preserved.
        let secondCause = 0x1234
        #expect(kk_channel_close_cause(channel, secondCause) == 0)
        #expect(kk_channel_close_cause(channel) == firstCause)
    }

    /// A plain `kk_channel_close` leaves the retained cause at 0 (normal close).
    @Test func closeWithoutCauseLeavesCauseEmpty() {
        let channel = kk_channel_create(1)
        #expect(kk_channel_close(channel) == 1)
        #expect(kk_channel_close_cause(channel) == 0)
    }

    /// `kk_channel_is_empty` tracks receivable elements: true on an empty
    /// channel, false while the buffer holds a value, true after the receive.
    @Test func isEmptyTracksBufferOccupancy() {
        let channel = kk_channel_create(1)
        #expect(kk_channel_is_empty(channel) == 1)

        #expect(kk_channel_try_send(channel, 42) == kChannelResultSuccess)
        #expect(kk_channel_is_empty(channel) == 0)

        var value = 0
        #expect(kk_channel_receive(channel, 0, &value) == kChannelResultSuccess)
        #expect(value == 42)
        #expect(kk_channel_is_empty(channel) == 1)
    }

    /// `close(cause)` retains the cause and keeps buffered elements
    /// receivable: receivers drain the buffer before observing the sentinel,
    /// matching upstream `SendChannel.close` semantics.
    @Test func closeWithCauseRetainsCauseAndKeepsBuffer() {
        let channel = kk_channel_create(3)
        #expect(kk_channel_try_send(channel, 10) == kChannelResultSuccess)
        #expect(kk_channel_try_send(channel, 20) == kChannelResultSuccess)
        #expect(kk_channel_is_empty(channel) == 0)

        let cause = 0x5EED
        #expect(kk_channel_close_cause(channel, cause) == 1)

        #expect(kk_channel_is_closed_for_send(channel) == 1)
        #expect(kk_channel_close_cause(channel) == cause)

        var value = 0
        #expect(kk_channel_receive(channel, 0, &value) == kChannelResultSuccess)
        #expect(value == 10)
    }

    /// `cancel` (upstream `ReceiveChannel.cancel` → `cancelInternal`) closes
    /// the channel, retains the cancellation cause, and DISCARDS the buffered
    /// elements: the next receive observes a closed result immediately.
    @Test func cancelDiscardsBufferAndRetainsCause() {
        let channel = kk_channel_create(3)
        #expect(kk_channel_try_send(channel, 10) == kChannelResultSuccess)
        #expect(kk_channel_try_send(channel, 20) == kChannelResultSuccess)

        let cause = 0x5EED
        #expect(__kk_channel_cancel_with_cause(channel, cause) == 1)

        #expect(kk_channel_is_closed_for_send(channel) == 1)
        #expect(kk_channel_close_cause(channel) == cause)
        // A closed channel is never `isEmpty` upstream (receive side is done).
        #expect(kk_channel_is_empty(channel) == 0)

        // Buffered elements are gone: the receive reports cancelled at once (KUU-1404).
        var value = 0
        #expect(kk_channel_receive(channel, 0, &value) == kChannelResultCancelled)

        // tryReceive boxes the retained cancellation cause.
        let box = __kk_channel_try_receive(channel)
        #expect(__kk_channel_result_status(box) == kChannelResultClosed)
        #expect(__kk_channel_result_cause(box) == cause)

        // Cancel is idempotent like close.
        #expect(__kk_channel_cancel_with_cause(channel, 0xBEEF) == 0)
        #expect(kk_channel_close_cause(channel) == cause)
    }

    /// `invokeOnClose` handlers observe the close cause (null when none):
    /// both the queued-handler path on `close(cause)`/`cancel` and the
    /// already-closed inline path receive the retained cause handle.
    /// The handler ABI is `(closureRaw, cause, outThrown) -> Int`.
    @Test func invokeOnCloseReceivesCloseCause() {
        let observed = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        observed.initialize(to: 0)
        defer { observed.deallocate() }
        let probe: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { closureRaw, causeArg, _ in
            UnsafeMutablePointer<Int>(bitPattern: closureRaw)!.pointee = causeArg
            return 0
        }
        let fnPtr = unsafeBitCast(probe, to: Int.self)
        let closureRaw = Int(bitPattern: observed)

        // Queued path: close(cause) delivers the retained cause.
        let ch1 = kk_channel_create(1)
        #expect(__kk_channel_invoke_on_close(ch1, fnPtr, closureRaw) == 1)
        let cause = kk_box_unit(0)
        #expect(kk_channel_close_cause(ch1, cause) == 1)
        #expect(observed.pointee == cause)

        // Already-closed path: registering after close invokes inline with
        // the same retained cause and reports "not queued".
        let ch2 = kk_channel_create(1)
        _ = kk_channel_close_cause(ch2, cause)
        #expect(__kk_channel_invoke_on_close(ch2, fnPtr, closureRaw) == 0)
        #expect(observed.pointee == cause)

        // Normal close delivers the Kotlin-null sentinel for the cause.
        observed.pointee = 0
        let ch3 = kk_channel_create(1)
        _ = kk_channel_close(ch3)
        #expect(__kk_channel_invoke_on_close(ch3, fnPtr, closureRaw) == 0)
        #expect(observed.pointee == runtimeNullSentinelInt)
    }

    /// `trySend` on a closed channel reports a closed token so the Kotlin
    /// `ChannelResult` wrapper can mark the result `isClosed`.
    @Test func trySendOnClosedChannelReturnsClosedToken() {
        let channel = kk_channel_create(1)
        _ = kk_channel_close(channel)
        #expect(kk_channel_try_send(channel, 1) == kChannelResultClosed)
    }

    /// `trySend` on a full buffered channel fails without closing.
    @Test func trySendOnFullChannelFailsWithoutClosing() {
        let channel = kk_channel_create(1)
        #expect(kk_channel_try_send(channel, 1) == kChannelResultSuccess)
        #expect(kk_channel_try_send(channel, 2) == kChannelResultFailed)
        #expect(kk_channel_is_closed_for_send(channel) == 0)
    }

    /// `__kk_channel_try_send` returns a `ChannelResult` box: success carries
    /// the `success` status, a full buffer reports `failed`, and a closed
    /// channel reports `closed` with the retained cause (or the materialised
    /// `ClosedSendChannelException` when closed without one).
    @Test func boxedTrySendEncodesChannelResultBox() {
        let channel = kk_channel_create(1)

        let successBox = __kk_channel_try_send(channel, 7)
        #expect(__kk_channel_result_status(successBox) == kChannelResultSuccess)
        #expect(__kk_channel_result_cause(successBox) == runtimeNullSentinelInt)

        let failedBox = __kk_channel_try_send(channel, 9)
        #expect(__kk_channel_result_status(failedBox) == kChannelResultFailed,
                "full buffer reports the failed status")
        #expect(__kk_channel_result_cause(failedBox) == runtimeNullSentinelInt)

        let cause = kk_box_unit(0) // reuse a registered object pointer as a fake Throwable handle
        _ = kk_channel_close_cause(channel, cause)
        let closedBox = __kk_channel_try_send(channel, 11)
        #expect(__kk_channel_result_status(closedBox) == kChannelResultClosed)
        #expect(__kk_channel_result_cause(closedBox) == cause)
        #expect(__kk_channel_result_value_or_null(closedBox) == runtimeNullSentinelInt)
    }

    /// A channel closed without a cause materialises upstream's
    /// `ClosedSendChannelException` into the trySend result box so
    /// `exceptionOrNull()`/`getOrThrow()` see `sendException` semantics.
    @Test func boxedTrySendOnNormallyClosedChannelSubstitutesSendException() {
        let channel = kk_channel_create(1)
        _ = kk_channel_close(channel)
        let box = __kk_channel_try_send(channel, 5)
        #expect(__kk_channel_result_status(box) == kChannelResultClosed)
        let cause = __kk_channel_result_cause(box)
        #expect(cause != 0 && cause != runtimeNullSentinelInt)
        let causePtr = UnsafeMutableRawPointer(bitPattern: cause)!
        let throwable = tryCast(causePtr, to: RuntimeThrowableBox.self)
        #expect(throwable?.exceptionFQName == "kotlinx.coroutines.channels.ClosedSendChannelException")
        #expect(throwable?.message == "Channel was closed")
    }

    /// The `__kk_channel_result_create` companion maker round-trips status,
    /// value, and cause through the box accessors.
    @Test func channelResultCreateRoundTripsBox() {
        let element = kk_box_unit(0)
        let successBox = __kk_channel_result_create(kChannelResultSuccess, element, 0)
        #expect(__kk_channel_result_status(successBox) == kChannelResultSuccess)
        #expect(__kk_channel_result_value_or_null(successBox) == element)

        let cause = kk_box_unit(0)
        let closedBox = __kk_channel_result_create(kChannelResultClosed, 0, cause)
        #expect(__kk_channel_result_status(closedBox) == kChannelResultClosed)
        #expect(__kk_channel_result_cause(closedBox) == cause)

        // A null cause (Kotlin `closed(null)`) arrives as the null sentinel and
        // is normalised back to "no cause".
        let nullClosedBox = __kk_channel_result_create(kChannelResultClosed, 0, runtimeNullSentinelInt)
        #expect(__kk_channel_result_cause(nullClosedBox) == runtimeNullSentinelInt)
    }

    // MARK: - KUU-1403: Channel.Factory sentinel capacities

    /// `Channel(Channel.BUFFERED)` (-2) resolves to the default 64-slot buffer
    /// through the residual `kk_channel_create` bridge: trySend succeeds
    /// without a receiver until the buffer is full.
    @Test func bufferedSentinelCapacityUsesDefaultBufferSize() {
        let channel = kk_channel_create(-2)
        #expect(runtimeChannelHandle(channel).capacity == 64)
        for i in 1 ... 64 {
            #expect(kk_channel_try_send(channel, i) == kChannelResultSuccess)
        }
        #expect(kk_channel_try_send(channel, 65) == kChannelResultFailed)
        for i in 1 ... 64 {
            #expect(channelReceiveValue(channel, 0) == i)
        }
        _ = kk_channel_close(channel)
    }

    /// `Channel(Channel.CONFLATED)` (-1) keeps only the latest value: sends
    /// never fail while the channel is open, and a receive observes only the
    /// most recent element.
    @Test func conflatedSentinelCapacityKeepsLatestValue() {
        let channel = kk_channel_create(-1)
        #expect(runtimeChannelHandle(channel).capacity == 1)
        #expect(kk_channel_try_send(channel, 1) == kChannelResultSuccess)
        #expect(kk_channel_try_send(channel, 2) == kChannelResultSuccess)
        #expect(kk_channel_try_send(channel, 3) == kChannelResultSuccess)
        #expect(channelReceiveValue(channel, 0) == 3)
        // `send` likewise never suspends on a conflated channel.
        #expect(kk_channel_send(channel, 4, 0) == kChannelResultSuccess)
        #expect(kk_channel_send(channel, 5, 0) == kChannelResultSuccess)
        #expect(channelReceiveValue(channel, 0) == 5)
        _ = kk_channel_close(channel)
    }

    /// `Channel(Channel.UNLIMITED)` keeps its unbounded buffer: trySend never
    /// reports a full channel.
    @Test func unlimitedSentinelCapacityNeverReportsFull() {
        let channel = kk_channel_create(Int.max)
        for i in 1 ... 128 {
            #expect(kk_channel_try_send(channel, i) == kChannelResultSuccess)
        }
        _ = kk_channel_close(channel)
    }

    /// `OPTIONAL_CHANNEL` (-3) resolves to the default 64-slot buffer through
    /// the residual create bridge — upstream treats it as an internal
    /// "implementation default" marker that ChannelFlow.produceCapacity
    /// normalizes to BUFFERED before a channel is allocated. The bundled
    /// Kotlin factories reject a raw -3 with IllegalArgumentException before
    /// reaching here, matching upstream's public `Channel(capacity)` behavior.
    @Test func optionalChannelSentinelUsesDefaultBuffer() {
        let channel = kk_channel_create(-3)
        #expect(runtimeChannelHandle(channel).capacity == 64)
        for i in 1 ... 64 {
            #expect(kk_channel_try_send(channel, i) == kChannelResultSuccess)
        }
        #expect(kk_channel_try_send(channel, 65) == kChannelResultFailed)
        _ = kk_channel_close(channel)
    }

    /// The with-policy bridge resolves the same sentinels plus the upstream
    /// `RENDEZVOUS`-with-overflow rule: `Channel(0, DROP_OLDEST)` is a
    /// one-slot conflated channel, `Channel(BUFFERED, DROP_LATEST)` a one-slot
    /// channel that keeps the first element.
    @Test func withPolicyResolvesSentinelsAndRendezvousOverflow() {
        let dropOldest = __kk_channel_create_with_policy(0, 1)
        #expect(runtimeChannelHandle(dropOldest).capacity == 1)
        #expect(kk_channel_try_send(dropOldest, 10) == kChannelResultSuccess)
        #expect(kk_channel_try_send(dropOldest, 20) == kChannelResultSuccess)
        #expect(channelReceiveValue(dropOldest, 0) == 20)
        _ = kk_channel_close(dropOldest)

        let bufferedDropLatest = __kk_channel_create_with_policy(-2, 2)
        #expect(runtimeChannelHandle(bufferedDropLatest).capacity == 1)
        #expect(kk_channel_try_send(bufferedDropLatest, 7) == kChannelResultSuccess)
        #expect(kk_channel_try_send(bufferedDropLatest, 8) == kChannelResultSuccess)
        #expect(channelReceiveValue(bufferedDropLatest, 0) == 7)
        _ = kk_channel_close(bufferedDropLatest)

        // OPTIONAL_CHANNEL (-3) shares BUFFERED's resolution: SUSPEND expands
        // to the default 64-slot buffer, a non-suspend policy keeps one slot.
        let optionalSuspend = __kk_channel_create_with_policy(-3, 0)
        #expect(runtimeChannelHandle(optionalSuspend).capacity == 64)
        _ = kk_channel_close(optionalSuspend)
        let optionalDropOldest = __kk_channel_create_with_policy(-3, 1)
        #expect(runtimeChannelHandle(optionalDropOldest).capacity == 1)
        _ = kk_channel_close(optionalDropOldest)
    }

    /// KUU-3847: channel-family handles carry no `kk_object_new` nominal tag,
    /// so `kk_op_is`/`kk_op_cast` recover the kotlinx nominal (`Channel`,
    /// implementing `SendChannel` + `ReceiveChannel`, and `ChannelIterator`)
    /// instead of failing `is`/`as` checks — the ClassCastException that
    /// previously escaped `consume`/`consumeEach` as an unhandled top-level
    /// exception.
    @Test func channelFamilyHandlesAnswerNominalTypeChecks() {
        func nominalToken(_ fqName: String) -> Int {
            Int((runtimeStableNominalTypeID(fqName: fqName) << RuntimeTypeTokenEncoding.payloadShift)
                | RuntimeTypeTokenEncoding.nominalBase)
        }
        let channel = kk_channel_create(1)
        defer { _ = kk_channel_close(channel) }
        let channelToken = nominalToken("kotlinx.coroutines.channels.Channel")
        #expect(kk_op_is(channel, channelToken) == 1)
        #expect(kk_op_is(channel, nominalToken("kotlinx.coroutines.channels.SendChannel")) == 1)
        #expect(kk_op_is(channel, nominalToken("kotlinx.coroutines.channels.ReceiveChannel")) == 1)
        var thrown = 0
        #expect(kk_op_cast(channel, channelToken, &thrown) == channel)
        #expect(thrown == 0)
        // Unrelated nominals still reject the handle.
        #expect(kk_op_is(channel, nominalToken("kotlinx.coroutines.Job")) == 0)
        let iterator = kk_channel_iterator(channel)
        #expect(kk_op_is(iterator, nominalToken("kotlinx.coroutines.channels.ChannelIterator")) == 1)
    }

    @Test func channelIteratorRepeatedHasNextPreservesBufferedValues() {
        let channel = kk_channel_create(2)
        #expect(kk_channel_try_send(channel, 11) == kChannelResultSuccess)
        #expect(kk_channel_try_send(channel, 22) == kChannelResultSuccess)
        _ = kk_channel_close(channel)
        let iterator = kk_channel_iterator(channel)
        var thrown = 0
        #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_channel_iterator_next(iterator) == 11)
        #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_channel_iterator_next(iterator) == 22)
        for _ in 0..<2 {
            #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 0)
            #expect(thrown == 0)
        }
    }

    @Test func channelIteratorRepeatedHasNextPreservesNullableValueAndCloseCause() {
        let channel = kk_channel_create(2)
        #expect(kk_channel_try_send(channel, runtimeNullSentinelInt) == kChannelResultSuccess)
        #expect(kk_channel_try_send(channel, 22) == kChannelResultSuccess)
        let cause = runtimeAllocateIllegalStateException(message: "closed")
        _ = kk_channel_close_cause(channel, cause)
        let iterator = kk_channel_iterator(channel)
        var thrown = 0
        for _ in 0..<2 {
            #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 1)
            #expect(thrown == 0)
        }
        #expect(kk_channel_iterator_next(iterator) == runtimeNullSentinelInt)
        for _ in 0..<2 {
            #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 1)
            #expect(thrown == 0)
        }
        #expect(kk_channel_iterator_next(iterator) == 22)
        #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == cause)
    }

    @Test func channelIteratorRepeatedHasNextKeepsPeekedValueAfterCancellation() {
        let channel = kk_channel_create(1)
        #expect(kk_channel_try_send(channel, 7) == kChannelResultSuccess)
        let iterator = kk_channel_iterator(channel)
        var thrown = 0
        #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 1)
        #expect(thrown == 0)

        let cause = runtimeAllocateCancellationException(message: "stop")
        #expect(__kk_channel_cancel_with_cause(channel, cause) == 1)
        #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_channel_iterator_next(iterator) == 7)
        #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == cause)
    }

    /// KUU-3847: `hasNext` ends iteration only on a cause-less close; a
    /// `close(cause)` channel drains its buffer and then surfaces the retained
    /// cause — upstream `ChannelIteratorImpl.hasNext` throws `closeCause` on
    /// `CHANNEL_END`, and only a cause-less close returns false.
    @Test func channelIteratorHasNextPropagatesCloseCause() {
        // Cause-less close -> hasNext reports false, nothing thrown.
        let plain = kk_channel_create(0)
        let plainIterator = kk_channel_iterator(plain)
        _ = kk_channel_close(plain)
        var thrown = 0
        #expect(kk_channel_iterator_hasNext(plainIterator, &thrown) == 0)
        #expect(thrown == 0)

        // close(cause) -> buffered elements drain first, then the cause throws.
        let channel = kk_channel_create(1)
        #expect(kk_channel_try_send(channel, 7) == kChannelResultSuccess)
        let cause = runtimeAllocateIllegalStateException(message: "boom")
        _ = kk_channel_close_cause(channel, cause)
        let iterator = kk_channel_iterator(channel)
        thrown = 0
        #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_channel_iterator_next(iterator) == 7)
        thrown = 0
        #expect(kk_channel_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == cause)
    }
}
