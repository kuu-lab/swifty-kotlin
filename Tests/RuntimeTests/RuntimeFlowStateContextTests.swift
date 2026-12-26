import Foundation
@testable import Runtime
import Testing

private final class FlowRetirementProbe {
    private let onDeinit: () -> Void
    init(onDeinit: @escaping () -> Void) { self.onDeinit = onDeinit }
    deinit { onDeinit() }
}

// Independent FlowState fixtures use only inert keys and ordinary ARC objects.
// No GCState, RuntimePointerSet, global metadata or runtime gate is touched.
@Suite
struct RuntimeFlowStateContextTests {
    @Test(arguments: [0, 1, 3])
    func independentRetainAndFinalRetirementPreserveOwnership(retains: Int) {
        var first = FlowState()
        var second = FlowState()
        let key: UInt = 7
        let otherKey: UInt = 8
        var firstMembership: Set<UInt> = [key, otherKey]
        var secondMembership: Set<UInt> = [key]
        let secondObject = NSObject()
        first.registerHandle(NSObject(), key: key)
        first.registerHandle(NSObject(), key: otherKey)
        second.registerHandle(secondObject, key: key)
        #expect(first.flowRetainCounts[key] == 1)
        #expect(second.flowRetainCounts[key] == 1)
        for _ in 0..<retains {
            let retained = first.retainHandle(key)
            #expect(retained)
        }
        #expect(first.flowRetainCounts[key] == retains + 1)
        #expect(second.flowRetainCounts[key] == 1)
        let unknownRetain = first.retainHandle(999)
        #expect(!unknownRetain)
        let unknownRetired = first.releaseHandle(999) { Issue.record("Unknown handle must not retire") }
        #expect(unknownRetired == nil)

        for _ in 0..<retains {
            let nonfinal = first.releaseHandle(key) { Issue.record("Nonfinal release must not retire") }
            #expect(nonfinal == nil)
        }
        #expect(first.flowRetainCounts[key] == 1)
        #expect(first.flowHandles[key] != nil)
        #expect(firstMembership.contains(key))
        let retired = first.releaseHandle(key) {
            _ = firstMembership.remove(key)
        }
        #expect(retired != nil)
        #expect(first.flowRetainCounts[key] == nil)
        #expect(first.flowHandles[key] == nil)
        let repeatedRetired = first.releaseHandle(key) { Issue.record("Repeated final release must not retire") }
        #expect(repeatedRetired == nil)
        #expect(firstMembership == [otherKey])
        #expect(first.flowRetainCounts[otherKey] == 1)
        #expect(secondMembership.contains(key))
        #expect(second.flowRetainCounts[key] == 1)
        #expect(second.flowHandles[key] === secondObject)
        let secondRetired = second.releaseHandle(key) { _ = secondMembership.remove(key) }
        #expect(secondRetired === secondObject)
        #expect(secondMembership.isEmpty)
        #expect(firstMembership == [otherKey])
        #expect(second.flowHandles[key] == nil)

    }

    @Test
    func finalRetirementReturnsObjectUntilCallerLeavesReservation() {
        let reservation = NSLock()
        var state = FlowState()
        let key: UInt = 9
        var events: [String] = []
        var probe: FlowRetirementProbe? = FlowRetirementProbe {
            let unlocked = reservation.try()
            if unlocked { reservation.unlock() }
            #expect(unlocked, "Retired object's deinit must be outside this reservation")
            events.append("deinit")
        }
        weak var weakProbe = probe
        reservation.lock()
        state.registerHandle(probe!, key: key)
        probe = nil
        #expect(weakProbe != nil)
        var retired = state.releaseHandle(key) { events.append("remove-membership") }
        #expect(retired != nil && weakProbe != nil)
        #expect(events == ["remove-membership"])
        #expect(state.flowHandles[key] == nil && state.flowRetainCounts[key] == nil)
        reservation.unlock()
        events.append("after-unlock")
        retired = nil
        #expect(weakProbe == nil)
        #expect(events == ["remove-membership", "after-unlock", "deinit"])
    }
}
