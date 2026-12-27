@testable import Runtime
import Dispatch
import Testing

/// Deliberately does not acquire the process-wide RuntimeTests isolation gate.
/// These fixtures own only local Swift state tables, not registered handles.
@Suite
struct RuntimeStateTableLifetimeTests {
    private final class DeinitProbe {
        let onDeinit: () -> Void

        init(onDeinit: @escaping () -> Void) {
            self.onDeinit = onDeinit
        }

        deinit { onDeinit() }
    }

    @Test func droppingTableReleasesItsLocalProbeAndSentinelExactlyOnce() {
        var releases = 0
        weak var weakProbe: DeinitProbe?
        weak var weakSentinel: RuntimeStringBox?
        do {
            let table = RuntimeStateTable(FlowState())
            do {
                let probe = DeinitProbe { releases += 1 }
                let sentinel = RuntimeStringBox("local sentinel")
                weakProbe = probe
                weakSentinel = sentinel
                table.withLock { state in
                    state.flowHandles[1] = probe
                    state.flowHandles[2] = sentinel
                }
            }
            #expect(weakProbe != nil)
            #expect(weakSentinel != nil)
            #expect(releases == 0)
            withExtendedLifetime(table) {}
        }
        #expect(weakProbe == nil)
        #expect(weakSentinel == nil)
        #expect(releases == 1)
    }

    @Test func independentTablesHaveIndependentLocksAndMaps() {
        let first = RuntimeStateTable(FlowState())
        let second = RuntimeStateTable(FlowState())
        let firstLocked = DispatchSemaphore(value: 0)
        let finishFirst = DispatchSemaphore(value: 0)
        let firstDone = DispatchSemaphore(value: 0)
        let secondDone = DispatchSemaphore(value: 0)

        DispatchQueue.global().async {
            first.withLock { state in
                state.flowRetainCounts[1, default: 0] += 1
                firstLocked.signal()
                _ = finishFirst.wait(timeout: .now() + .seconds(5))
            }
            firstDone.signal()
        }
        guard firstLocked.wait(timeout: .now() + .seconds(5)) == .success else {
            finishFirst.signal()
            Issue.record("First local table lock was not acquired")
            return
        }
        DispatchQueue.global().async {
            second.withLock { state in
                state.flowRetainCounts[1, default: 0] += 10
            }
            secondDone.signal()
        }
        let independent = secondDone.wait(timeout: .now() + .seconds(2))
        finishFirst.signal()
        #expect(independent == .success)
        #expect(firstDone.wait(timeout: .now() + .seconds(5)) == .success)
        if independent != .success {
            #expect(secondDone.wait(timeout: .now() + .seconds(5)) == .success)
        }

        DispatchQueue.concurrentPerform(iterations: 256) { _ in
            first.withLock { $0.flowRetainCounts[1, default: 0] += 1 }
            second.withLock { $0.flowRetainCounts[1, default: 0] += 2 }
        }
        #expect(first.withLock { $0.flowRetainCounts[1] } == 257)
        #expect(second.withLock { $0.flowRetainCounts[1] } == 522)
    }
}
