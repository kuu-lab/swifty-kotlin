#if canImport(Testing)
import Dispatch
import Foundation
@testable import LSPServer
import Testing

@Suite("LSP.DebounceScheduler")
struct DebounceSchedulerTests {
    private final class Payload: @unchecked Sendable {}

    @Test
    func cancelReleasesPendingCaptureBeforeQueueRuns() throws {
        let queue = DispatchQueue(label: "lsp-debounce-release-test")
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        queue.async {
            entered.signal()
            release.wait()
        }
        var released = false
        defer { if !released { release.signal() } }
        try #require(entered.wait(timeout: .now() + 5) == .success)

        let scheduler = DispatchLSPDebounceScheduler(queue: queue)
        let canceledRan = DispatchSemaphore(value: 0)
        var payload: Payload? = Payload()
        weak var weakPayload = payload
        let task = scheduler.schedule(after: .nanoseconds(0)) { [captured = payload!] in
            withExtendedLifetime(captured) { _ = canceledRan.signal() }
        }
        payload = nil
        #expect(weakPayload != nil)
        task.cancel()
        task.cancel()
        #expect(weakPayload == nil, "Cancel must release captures while the queue is blocked")

        release.signal()
        released = true
        let normalRan = DispatchSemaphore(value: 0)
        let normal = scheduler.schedule(after: .nanoseconds(0)) { _ = normalRan.signal() }
        #expect(normalRan.wait(timeout: .now() + 5) == .success)
        #expect(canceledRan.wait(timeout: .now()) == .timedOut)
        withExtendedLifetime((task, normal)) {}
    }

    @Test
    func pendingOperationIsConsumedOnlyOnceInBothCancelRunOrders() throws {
        let canceledRan = DispatchSemaphore(value: 0)
        let canceled = DispatchLSPPendingOperation { _ = canceledRan.signal() }
        canceled.cancel()
        canceled.cancel()
        canceled.run()
        #expect(canceledRan.wait(timeout: .now()) == .timedOut)

        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let ran = DispatchSemaphore(value: 0)
        let running = DispatchLSPPendingOperation {
            started.signal()
            release.wait()
            ran.signal()
        }
        DispatchQueue.global().async {
            running.run()
            finished.signal()
        }
        var released = false
        defer { if !released { release.signal() } }
        try #require(started.wait(timeout: .now() + 5) == .success)
        // Run already owns the closure. Cancel must neither interrupt it nor
        // retain it in the pending slot, and a second run cannot execute it.
        running.cancel()
        running.run()
        release.signal()
        released = true
        #expect(finished.wait(timeout: .now() + 5) == .success)
        #expect(ran.wait(timeout: .now()) == .success)
        #expect(ran.wait(timeout: .now()) == .timedOut)
        running.run()
        #expect(ran.wait(timeout: .now()) == .timedOut)
    }
}

#endif
