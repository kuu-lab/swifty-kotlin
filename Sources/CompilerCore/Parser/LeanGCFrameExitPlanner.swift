import Foundation

public enum LeanGCFrameExitPlanner {
    public enum Event: Int {
        case frameLeave = 0
        case shadowPop = 1
        case stackTraceExit = 2
        case returnValue = 3
    }

    public struct Plan {
        public let rootFrameExitCount: Int
        public let handoffPendingRoot: Bool
        public let events: [Event]
    }

    public static func plan(rootFrameInstalled: Bool, handoffReturn: Bool, exceptional: Bool) -> Plan? {
        let input: [UInt64] = [
            rootFrameInstalled ? 1 : 0,
            handoffReturn ? 1 : 0,
            exceptional ? 1 : 0,
        ]
        guard let output = LeanParser.gcFrameExitPlan(input),
              output.count >= 3,
              let eventCount = Int(exactly: output[2]),
              output.count == 3 + eventCount
        else { return nil }
        guard let rootFrameExitCount = Int(exactly: output[0]) else { return nil }
        var events: [Event] = []
        events.reserveCapacity(eventCount)
        for word in output.dropFirst(3) {
            guard let raw = Int(exactly: word), let event = Event(rawValue: raw) else { return nil }
            events.append(event)
        }
        return Plan(
            rootFrameExitCount: rootFrameExitCount,
            handoffPendingRoot: output[1] != 0,
            events: events
        )
    }
}
