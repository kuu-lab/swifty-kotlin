import Dispatch
import Foundation
@testable import Runtime
import RuntimeABI
import Testing

private final class ChannelCancellationResult: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = -1
    func set(_ value: Int) { lock.lock(); stored = value; lock.unlock() }
    func get() -> Int { lock.lock(); defer { lock.unlock() }; return stored }
}

private func waitForCancellationWaiters(_ channel: RuntimeChannelHandle, sending: Bool, count: Int) -> Bool {
    let deadline = DispatchTime.now() + .seconds(2)
    repeat {
        let counts = channel.suspendedWaiterCountsSnapshot()
        if counts.senders == (sending ? count : 0), counts.receivers == (sending ? 0 : count) { return true }
        Thread.sleep(forTimeInterval: 0.001)
    } while DispatchTime.now() < deadline
    return false
}

@Suite(.serialized)
struct RuntimeChannelReceiveResultTests {
    @Test(arguments: [false, true], [false, true])
    func receiveResultPreservesBufferedValueAndTerminalCause(catching: Bool, cancelled: Bool) {
        let cause = runtimeAllocateCancellationException(message: "terminal cause")
        defer { _ = runtimeReleaseObject(cause) }
        let channel = kk_channel_create(1)
        defer { _ = runtimeReleaseObject(channel) }
        func receiveBox() -> Int {
            catching ? __kk_channel_receive_catching(channel, 0) : __kk_channel_try_receive(channel)
        }
        #expect(kk_channel_try_send(channel, 17) == kChannelResultSuccess)
        let valueBox = receiveBox()
        defer { _ = runtimeReleaseObject(valueBox) }
        #expect(__kk_channel_result_status(valueBox) == kChannelResultSuccess)
        #expect(__kk_channel_result_value_or_null(valueBox) == 17)
        #expect(__kk_channel_result_cause(valueBox) == runtimeNullSentinelInt)

        if cancelled {
            #expect(__kk_channel_cancel_with_cause(channel, cause) == 1)
        } else {
            #expect(kk_channel_close_cause(channel, cause) == 1)
        }
        let closedBox = receiveBox()
        defer { _ = runtimeReleaseObject(closedBox) }
        #expect(__kk_channel_result_status(closedBox) == (catching && cancelled ? kChannelResultCancelled : kChannelResultClosed))
        #expect(__kk_channel_result_value_or_null(closedBox) == runtimeNullSentinelInt)
        #expect(__kk_channel_result_cause(closedBox) == cause)
    }
}

@Suite(.serialized)
struct RuntimeChannelJobCancellationTests {
    @Test(arguments: [false, true], [(buffered: false, select: false), (buffered: false, select: true), (buffered: true, select: false), (buffered: true, select: true)])
    func availableReceiveClaimsPendingSender(blocking: Bool, mode: (buffered: Bool, select: Bool)) throws {
        let raw = kk_channel_create(mode.buffered ? 1 : 0)
        let channel = try #require(runtimeChannelHandleObject(from: raw))
        let done = DispatchGroup()
        let sendResult = ChannelCancellationResult()
        let state = __kk_select_state_new()
        let clause = __kk_select_clause_new(state)
        defer {
            _ = channel.cancel()
            #expect(done.wait(timeout: .now() + .seconds(2)) == .success)
            _ = __kk_select_state_finish(state)
            _ = runtimeReleaseObject(raw)
        }
        if mode.buffered { #expect(channel.trySend(10) == .success) }
        if mode.select {
            try #require(__kk_select_poll_send(raw, clause, 20) == kChannelResultFailed)
            try #require(channel.selectWaiterCountsSnapshot().senders == 1)
        } else {
            done.enter()
            DispatchQueue.global().async { sendResult.set(channel.send(20).rawValue); done.leave() }
            try #require(waitForCancellationWaiters(channel, sending: true, count: 1))
        }
        func receiveValue() -> Int {
            var value = 0
            let status = blocking ? channel.receive(outValue: &value) : channel.tryReceive(outValue: &value)
            #expect(status == .success)
            return value
        }
        #expect(receiveValue() == (mode.buffered ? 10 : 20))
        if mode.select {
            #expect(__kk_select_selected_clause(state) == clause)
            #expect(channel.selectWaiterCountsSnapshot().senders == 0)
        } else {
            #expect(done.wait(timeout: .now() + .seconds(2)) == .success)
            #expect(sendResult.get() == kChannelResultSuccess)
            #expect(channel.suspendedWaiterCountsSnapshot().senders == 0)
        }
        if mode.buffered { #expect(receiveValue() == 20) }
        var scratch = 0
        #expect(channel.tryReceive(outValue: &scratch) == .failed)
    }

    @Test(arguments: [false, true], [false, true])
    func cancellationWakesOnlyTheSuspendedOperation(sending: Bool, ambientJob: Bool) {
        let channel = RuntimeChannelHandle(capacity: 0)
        let job = RuntimeJobHandle()
        job.markStarted()
        let state = RuntimeContinuationState(functionID: 999)
        state.jobHandle = job
        job.continuationState = state
        let pointer = Unmanaged.passRetained(state).toOpaque()
        let continuation = ambientJob ? 0 : Int(bitPattern: pointer)
        let result = ChannelCancellationResult()
        let done = DispatchGroup()
        done.enter()
        defer {
            _ = channel.cancel()
            #expect(done.wait(timeout: .now() + .seconds(2)) == .success)
            Unmanaged<RuntimeContinuationState>.fromOpaque(pointer).release()
        }
        DispatchQueue.global().async {
            if ambientJob { RuntimeJobHandle.current = job }
            defer {
                if ambientJob { RuntimeJobHandle.current = nil }
                done.leave()
            }
            var value = 0
            let status = sending ? channel.send(42, continuation: continuation)
                : channel.receive(continuation: continuation, outValue: &value)
            result.set(status.rawValue)
            _ = job.complete(with: 0)
        }
        #expect(waitForCancellationWaiters(channel, sending: sending, count: 1))
        _ = job.cancel()
        #expect(done.wait(timeout: .now() + .seconds(2)) == .success)
        #expect(result.get() == kChannelResultCancelled)
        #expect(waitForCancellationWaiters(channel, sending: sending, count: 0))
        #expect(channel.trySend(99) == .failed)
        var value = 0
        #expect(channel.tryReceive(outValue: &value) == .failed)
        #expect(job.completedSnapshot())
    }

    @Test(arguments: [false, true])
    func cancellingOneWaiterPreservesOtherJobsAndFIFO(sending: Bool) {
        let channel = RuntimeChannelHandle(capacity: 0)
        let job = RuntimeJobHandle()
        job.markStarted()
        let state = RuntimeContinuationState(functionID: 998)
        state.jobHandle = job
        let pointer = Unmanaged.passRetained(state).toOpaque()
        let continuation = Int(bitPattern: pointer)
        let cancelledResult = ChannelCancellationResult()
        let results = [ChannelCancellationResult(), ChannelCancellationResult()]
        let values = [ChannelCancellationResult(), ChannelCancellationResult()]
        let cancelledDone = DispatchGroup()
        let otherDone = DispatchGroup()
        cancelledDone.enter()
        defer {
            _ = channel.cancel()
            #expect(cancelledDone.wait(timeout: .now() + .seconds(2)) == .success)
            #expect(otherDone.wait(timeout: .now() + .seconds(2)) == .success)
            Unmanaged<RuntimeContinuationState>.fromOpaque(pointer).release()
        }
        DispatchQueue.global().async {
            var value = 0
            let status = sending ? channel.send(11, continuation: continuation)
                : channel.receive(continuation: continuation, outValue: &value)
            cancelledResult.set(status.rawValue)
            _ = job.complete(with: 0)
            cancelledDone.leave()
        }
        #expect(waitForCancellationWaiters(channel, sending: sending, count: 1))
        for index in 0..<2 {
            otherDone.enter()
            DispatchQueue.global().async {
                var value = 0
                let status = sending ? channel.send(42 + index) : channel.receive(outValue: &value)
                values[index].set(value)
                results[index].set(status.rawValue)
                otherDone.leave()
            }
            #expect(waitForCancellationWaiters(channel, sending: sending, count: index + 2))
        }
        _ = job.cancel()
        #expect(cancelledDone.wait(timeout: .now() + .seconds(2)) == .success)
        #expect(cancelledResult.get() == kChannelResultCancelled)
        #expect(waitForCancellationWaiters(channel, sending: sending, count: 2))
        for index in 0..<2 {
            if sending {
                var value = 0
                #expect(channel.tryReceive(outValue: &value) == .success)
                #expect(value == 42 + index)
            } else {
                #expect(channel.trySend(42 + index) == .success)
            }
        }
        #expect(otherDone.wait(timeout: .now() + .seconds(2)) == .success)
        for index in 0..<2 {
            #expect(results[index].get() == kChannelResultSuccess)
            if !sending { #expect(values[index].get() == 42 + index) }
        }
        #expect(waitForCancellationWaiters(channel, sending: sending, count: 0))
    }
}

private final class ProducerCompletionCloseGate: @unchecked Sendable {
    let entered = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
}
private let producerCompletionCloseGate = ProducerCompletionCloseGate()

@_cdecl("runtime_test_producer_completion_close_gate")
private func runtime_test_producer_completion_close_gate(_: Int, _: Int, _ thrown: UnsafeMutablePointer<Int>?) -> Int {
    thrown?.pointee = 0
    producerCompletionCloseGate.entered.signal()
    _ = producerCompletionCloseGate.release.wait(timeout: .now() + .seconds(5))
    return 0
}

@Suite(.serialized)
struct RuntimeProducerCompletionOrderingTests {
    @Test(arguments: [false, true])
    func producerCreationReturnsChannelAndDeliversFailureOnReceive(withContinuation: Bool) throws {
        let cause = runtimeAllocateIllegalStateException(message: "producer entry failed")
        let causeRoot = RuntimeGCRootedValue(cause)
        defer { withExtendedLifetime(causeRoot) {} }
        let producer: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, thrown in
            thrown?.pointee = Int(kk_coroutine_launcher_arg_get(continuation, 1))
            return 0
        }
        let entry = unsafeBitCast(producer, to: Int.self)
        let channelRaw: Int
        if withContinuation {
            let continuation = kk_coroutine_continuation_new(entry)
            _ = kk_coroutine_launcher_arg_set(continuation, 1, Int64(cause))
            channelRaw = kk_kxmini_produce_with_cont(entry, continuation)
        } else {
            channelRaw = kk_produce(entry, cause)
        }
        let channel = try #require(runtimeChannelHandleObject(from: channelRaw))
        let channelRoot = RuntimeGCRootedValue(channelRaw)
        defer { withExtendedLifetime(channelRoot) {} }

        let deadline = DispatchTime.now() + .seconds(2)
        while !channel.isClosedForReceive && DispatchTime.now() < deadline {
            Thread.sleep(forTimeInterval: 0.001)
        }
        try #require(channel.isClosedForReceive, "Producer did not close its channel")
        #expect(channel.closeCauseSnapshot() == cause)
        var thrown = 0
        let status = kk_channel_receive(channelRaw, 0, nil, &thrown)
        #expect(kk_channel_is_closed_token(status) == 1)
        #expect(thrown == cause)
    }

    @Test
    func producerCreationHasNoDirectThrownResultChannel() throws {
        for (name, secondParameter) in [("kk_produce", "capture0"),
                                        ("kk_kxmini_produce_with_cont", "continuation")] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.parameters.map(\.name) == ["entryPointRaw", secondParameter])
            #expect(spec.parameterTypeStrings == ["intptr_t", "intptr_t"])
            #expect(spec.returnType == .intptr)
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            let extern = try #require(RuntimeABIExterns.externDecl(named: name))
            #expect(extern.parameterTypes == spec.parameterTypeStrings)
        }
        let checked = try #require(RuntimeABISpec.byName["kk_channel_receive"])
        #expect(checked.isThrowing)
        #expect(checked.parameters.last?.name == "outThrown")
    }

    @Test(arguments: [false, true], [false, true])
    func producerCreationDefersScopeOutcomeToReceive(withContinuation: Bool, cancelled: Bool) throws {
        let previousKey = RuntimeCoroutineScopeTaskKey.installedKey
        let taskKey = RuntimeCoroutineScopeTaskKey.installFreshKey()
        defer {
            RuntimeCoroutineScope.removeScope(forTask: taskKey)
            RuntimeCoroutineScopeTaskKey.restoreKey(previousKey)
        }

        let cause = runtimeAllocateCancellationException(message: "cancelled parent")
        let causeRoot = RuntimeGCRootedValue(cause)
        defer { withExtendedLifetime(causeRoot) {} }
        let probe = ChannelCancellationResult()
        let probeRaw = runtimeRegisterObject(probe)
        let probeRoot = RuntimeGCRootedValue(probeRaw)
        defer { withExtendedLifetime(probeRoot) {} }

        let scope = RuntimeCoroutineScope()
        let scheduler = try #require(resolveLiveRuntimeHandle(scope.schedulerForTest(), as: RuntimeTestScheduler.self))
        RuntimeCoroutineScope.current = scope
        if cancelled { scope.cancel(message: "cancelled parent", cause: cause) }
        let producer: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, thrown in
            let probeRaw = Int(kk_coroutine_launcher_arg_get(continuation, 1))
            resolveRuntimeHandle(probeRaw, as: ChannelCancellationResult.self)?.set(1)
            thrown?.pointee = 0
            return 0
        }
        let entry = unsafeBitCast(producer, to: Int.self)
        let channelRaw: Int
        if withContinuation {
            let continuation = kk_coroutine_continuation_new(entry)
            _ = kk_coroutine_launcher_arg_set(continuation, 1, Int64(probeRaw))
            channelRaw = kk_kxmini_produce_with_cont(entry, continuation)
        } else {
            channelRaw = kk_produce(entry, probeRaw)
        }
        let channel = try #require(runtimeChannelHandleObject(from: channelRaw))
        let channelRoot = RuntimeGCRootedValue(channelRaw)
        defer { withExtendedLifetime(channelRoot) {} }
        #expect(probe.get() == -1)
        scheduler.runCurrent()
        try #require(channel.isClosedForReceive)
        #expect(channel.closeCauseSnapshot() == (cancelled ? cause : 0))
        #expect(probe.get() == (cancelled ? -1 : 1))
        var thrown = cancelled ? 0 : cause
        let status = kk_channel_receive(channelRaw, 0, nil, &thrown)
        #expect(kk_channel_is_closed_token(status) == 1)
        if cancelled {
            #expect(thrown == cause)
        } else {
            #expect(thrown != cause)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName
                == "kotlinx.coroutines.channels.ClosedReceiveChannelException")
        }
        try #require(scope.activeChildDescriptions().isEmpty)
        _ = scope.waitForChildren()
    }

    private func runProducerCompletionOrder(terminal: Int, failure: Int, expectedHandler: Int) throws {
        let channel = kk_channel_create(64)
        let object = try #require(runtimeChannelHandleObject(from: channel))
        let job = RuntimeJobHandle()
        job.producerChannel = channel
        if terminal != 2 { job.markStarted() }
        let callback: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = runtime_test_producer_completion_close_gate
        #expect(object.addCloseHandler(fnPtr: unsafeBitCast(callback, to: Int.self), closureRaw: 0))
        let completeDone = DispatchGroup()
        let blockingJoinDone = DispatchGroup()
        let blockingJoinStarted = DispatchSemaphore(value: 0)
        let blockingJoined = ChannelCancellationResult()
        completeDone.enter()
        var released = false
        defer {
            if !released { producerCompletionCloseGate.release.signal() }
            #expect(completeDone.wait(timeout: .now() + .seconds(2)) == .success)
            #expect(blockingJoinDone.wait(timeout: .now() + .seconds(2)) == .success)
        }
        DispatchQueue.global().async {
            switch terminal {
            case 0: _ = job.complete(with: 0)
            case 1: _ = job.completeExceptionally(with: failure)
            default: _ = job.cancel(message: "producer", cause: failure)
            }
            completeDone.leave()
        }
        #expect(producerCompletionCloseGate.entered.wait(timeout: .now() + .seconds(2)) == .success)
        let joined = ChannelCancellationResult()
        let handler = ChannelCancellationResult()
        job.addJoinResumer { joined.set($0) }
        _ = job.addCompletionHandler(onCancelling: false) { handler.set($0) }
        blockingJoinDone.enter()
        DispatchQueue.global().async {
            blockingJoinStarted.signal()
            blockingJoined.set(job.join())
            blockingJoinDone.leave()
        }
        #expect(blockingJoinStarted.wait(timeout: .now() + .seconds(2)) == .success)
        #expect(blockingJoinDone.wait(timeout: .now() + .milliseconds(50)) == .timedOut)
        #expect(!job.completedSnapshot())
        #expect(!job.completionSnapshot().completed)
        #expect(joined.get() == -1)
        #expect(handler.get() == -1)
        producerCompletionCloseGate.release.signal()
        released = true
        #expect(completeDone.wait(timeout: .now() + .seconds(2)) == .success)
        #expect(blockingJoinDone.wait(timeout: .now() + .seconds(2)) == .success)
        #expect(blockingJoined.get() == failure)
        #expect(joined.get() == failure)
        #expect(handler.get() == expectedHandler)
        #expect(object.closeCauseSnapshot() == failure)
        #expect(job.completedSnapshot())
    }

    @Test
    func closeCallbacksFinishBeforeJoinOrCompletionHandlers_normal() throws {
        try runProducerCompletionOrder(terminal: 0, failure: 0, expectedHandler: runtimeNullSentinelInt)
    }

    @Test
    func closeCallbacksFinishBeforeJoinOrCompletionHandlers_exceptional() throws {
        let failure = runtimeAllocateIllegalStateException(message: "producer")
        try runProducerCompletionOrder(terminal: 1, failure: failure, expectedHandler: failure)
    }

    @Test
    func closeCallbacksFinishBeforeJoinOrCompletionHandlers_cancelled() throws {
        let failure = runtimeAllocateIllegalStateException(message: "producer")
        try runProducerCompletionOrder(terminal: 2, failure: failure, expectedHandler: failure)
    }
}

import Foundation
@testable import Runtime
import Testing

@Suite(.serialized)
struct RuntimeProducerChannelCancellationTests {
    @Test(arguments: [false, true])
    func cancellingClosedChannelDiscardsBufferAndPreservesCloseCause(explicitCause: Bool) {
        let channel = RuntimeChannelHandle(capacity: 1)
        #expect(channel.send(7) == .success)
        let cause = explicitCause ? runtimeAllocateCancellationException(message: "first close") : 0
        #expect(channel.close(cause: cause))
        #expect(!channel.cancel(cause: runtimeAllocateCancellationException(message: "later cancel")))
        var value = 0
        #expect(channel.tryReceive(outValue: &value) == .closed)
        #expect(channel.closeCauseSnapshot() == cause)
    }

    @Test
    func closedChannelThrowingOperationsPreserveOriginalCause() {
        let channel = RuntimeChannelHandle(capacity: 1)
        let cause = runtimeAllocateCancellationException(message: "original cause")
        #expect(channel.close(cause: cause))
        let pointer = Unmanaged.passRetained(channel).toOpaque()
        defer { Unmanaged<RuntimeChannelHandle>.fromOpaque(pointer).release() }
        var thrown = 0
        _ = kk_channel_receive(Int(bitPattern: pointer), 0, nil, &thrown)
        #expect(thrown == cause)
        thrown = 0
        _ = kk_channel_send(Int(bitPattern: pointer), 9, 0, &thrown)
        #expect(thrown == cause)
    }

    @Test(arguments: [false, true])
    func cancellingOpenReceiveChannelStopsItsProducer(explicitCause: Bool) {
        let channel = RuntimeChannelHandle(capacity: 1)
        let job = RuntimeJobHandle()
        job.markStarted()
        let scope = RuntimeCoroutineScope()
        scope.adoptJob(job)
        channel.bindProducerScope(scope)
        let pointer = Unmanaged.passRetained(channel).toOpaque()
        defer {
            _ = job.cancel()
            _ = job.complete(with: 0)
            Unmanaged<RuntimeChannelHandle>.fromOpaque(pointer).release()
        }
        let cause = explicitCause
            ? runtimeAllocateCancellationException(message: "stop producer")
            : runtimeNullSentinelInt

        #expect(__kk_channel_cancel_with_cause(Int(bitPattern: pointer), cause) == 1)
        #expect(job.cancellationSnapshot())
        #expect(scope.isCancelled)
        if explicitCause { #expect(job.cancellationCauseSnapshot() == cause) }
    }

    @Test(arguments: [false, true])
    func cancellingAlreadyClosedReceiveChannelReturnsZeroAndCancelsScope(explicitCause: Bool) {
        let channel = RuntimeChannelHandle(capacity: 1)
        let job = RuntimeJobHandle()
        job.markStarted()
        let scope = RuntimeCoroutineScope()
        scope.adoptJob(job)
        channel.bindProducerScope(scope)
        let pointer = Unmanaged.passRetained(channel).toOpaque()
        defer {
            _ = job.cancel()
            _ = job.complete(with: 0)
            Unmanaged<RuntimeChannelHandle>.fromOpaque(pointer).release()
        }
        #expect(channel.close())
        let cause = explicitCause
            ? runtimeAllocateCancellationException(message: "stop producer")
            : runtimeNullSentinelInt

        #expect(__kk_channel_cancel_with_cause(Int(bitPattern: pointer), cause) == 0)
        #expect(job.cancellationSnapshot())
        #expect(scope.isCancelled)
        if explicitCause { #expect(job.cancellationCauseSnapshot() == cause) }
    }
}


@Suite(.serialized)
struct RuntimeChannelBufferPolicyTests {
    @Test(arguments: [0, 1, 2], [1, 2])
    func acceptedOverflowRetainsCorrectBufferedValue(route: Int, policy: Int) {
        let channel = __kk_channel_create_with_policy(1, policy)
        defer {
            _ = kk_channel_close(channel)
            _ = runtimeReleaseObject(channel)
        }
        #expect(kk_channel_try_send(channel, 10) == kChannelResultSuccess)
        switch route {
        case 0:
            #expect(runtimeChannelHandleObject(from: channel)?.send(20) == .success)
        case 1:
            #expect(kk_channel_try_send(channel, 20) == kChannelResultSuccess)
        default:
            let state = __kk_select_state_new()
            defer { _ = __kk_select_state_finish(state) }
            let clause = __kk_select_clause_new(state)
            #expect(__kk_select_poll_send(channel, clause, 20) == kChannelResultSuccess)
            #expect(__kk_select_selected_clause(state) == clause)
            #expect(__kk_select_poll_send(channel, clause, 99) == kChannelResultSuccess)
        }
        let result = __kk_channel_try_receive(channel)
        #expect(__kk_channel_result_status(result) == kChannelResultSuccess)
        #expect(__kk_channel_result_value_or_null(result) == (policy == 1 ? 20 : 10))
        #expect(__kk_channel_result_status(__kk_channel_try_receive(channel)) == kChannelResultFailed)
    }
}
