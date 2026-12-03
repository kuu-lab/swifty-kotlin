import Foundation

public enum LeanCoroutineResumePlanner {
    public struct Input: Equatable, Sendable {
        public var isFirstBlock: Bool
        public var hasTransition: Bool
        public var hasThrownResultSlot: Bool
        public var isMutexAcquisition: Bool
        public var hasOverrideSlot: Bool
        public var hasPlanSlot: Bool

        public init(
            isFirstBlock: Bool,
            hasTransition: Bool,
            hasThrownResultSlot: Bool,
            isMutexAcquisition: Bool,
            hasOverrideSlot: Bool,
            hasPlanSlot: Bool
        ) {
            self.isFirstBlock = isFirstBlock
            self.hasTransition = hasTransition
            self.hasThrownResultSlot = hasThrownResultSlot
            self.isMutexAcquisition = isMutexAcquisition
            self.hasOverrideSlot = hasOverrideSlot
            self.hasPlanSlot = hasPlanSlot
        }

        var flags: UInt64 {
            (isFirstBlock ? 1 : 0)
                | (hasTransition ? 2 : 0)
                | (hasThrownResultSlot ? 4 : 0)
                | (isMutexAcquisition ? 8 : 0)
                | (hasOverrideSlot ? 16 : 0)
                | (hasPlanSlot ? 32 : 0)
        }
    }

    public enum ExceptionRoute: UInt64, Equatable, Sendable {
        case copyIntoThrownSlot = 0
        case exitContinuationAndRethrow = 1
    }

    public enum SlotSource: UInt64, Equatable, Sendable {
        case none = 0
        case plan = 1
        case override = 2
    }

    public struct Decision: Equatable, Sendable {
        public let needsDispatcherEntry: Bool
        public let exceptionRoute: ExceptionRoute
        public let skipCancellationCheck: Bool
        public let slotSource: SlotSource
    }

    public static func decision(_ input: Input) -> Decision? {
        guard let encoded = LeanParser.coroutineResumeDecision(
            isFirstBlock: input.isFirstBlock ? 1 : 0, hasTransition: input.hasTransition ? 1 : 0,
            hasThrownResultSlot: input.hasThrownResultSlot ? 1 : 0, isMutexAcquisition: input.isMutexAcquisition ? 1 : 0,
            hasOverrideSlot: input.hasOverrideSlot ? 1 : 0, hasPlanSlot: input.hasPlanSlot ? 1 : 0
        ),
              let route = ExceptionRoute(rawValue: UInt64(encoded.exceptionRoute)),
              let source = SlotSource(rawValue: UInt64(encoded.slotSource))
        else { return nil }
        return Decision(
            needsDispatcherEntry: encoded.needsDispatcherEntry != 0,
            exceptionRoute: route,
            skipCancellationCheck: encoded.skipCancellationCheck != 0,
            slotSource: source
        )
    }

    public static func fallbackDecision(_ input: Input) -> Decision {
        Decision(
            needsDispatcherEntry: input.isFirstBlock || input.hasTransition,
            exceptionRoute: input.hasThrownResultSlot ? .copyIntoThrownSlot : .exitContinuationAndRethrow,
            skipCancellationCheck: input.isMutexAcquisition,
            slotSource: input.hasOverrideSlot ? .override : (input.hasPlanSlot ? .plan : .none)
        )
    }

    public static func authoritativeDecision(_ input: Input) -> Decision {
        decision(input) ?? fallbackDecision(input)
    }
}
