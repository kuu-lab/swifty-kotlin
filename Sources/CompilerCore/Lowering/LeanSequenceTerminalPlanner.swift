import Foundation

public enum LeanSequenceTerminalPlanner {
    public struct Input: Equatable, Sendable {
        public var calleeName: String
        public var declarationFQName: String?
        public var hasResolvedSymbol: Bool
        public var isFunctionSymbol: Bool
        public var sourceBackedSymbol: Bool
        public var hasReceiver: Bool
        public var receiver: ReceiverRepresentation
        public var argumentCount: Int

        public enum ReceiverRepresentation: Equatable, Sendable {
            case notSequence
            case runtimeBox
            case sourceObject
            case unknown
        }

        public init(
            calleeName: String,
            declarationFQName: String?,
            hasResolvedSymbol: Bool,
            isFunctionSymbol: Bool,
            sourceBackedSymbol: Bool,
            hasReceiver: Bool,
            receiver: ReceiverRepresentation,
            argumentCount: Int
        ) {
            self.calleeName = calleeName
            self.declarationFQName = declarationFQName
            self.hasResolvedSymbol = hasResolvedSymbol
            self.isFunctionSymbol = isFunctionSymbol
            self.sourceBackedSymbol = sourceBackedSymbol
            self.hasReceiver = hasReceiver
            self.receiver = receiver
            self.argumentCount = argumentCount
        }
    }

    public enum Action: UInt64, Equatable, Sendable {
        case unmatched = 0
        case preserveSourceCall = 1
        case keepSourceImplementation = 2
        case rewriteRuntimeCall = 3
    }

    public enum Terminal: UInt64, Equatable, Sendable {
        case first = 1
        case firstOrNull = 2
        case last = 3
        case lastOrNull = 4
        case single = 5
        case singleOrNull = 6
        case count = 7

        public var runtimeCallee: String {
            switch self {
            case .first: "kk_sequence_first"
            case .firstOrNull: "kk_sequence_firstOrNull"
            case .last: "kk_sequence_last"
            case .lastOrNull: "kk_sequence_lastOrNull"
            case .single: "kk_sequence_single"
            case .singleOrNull: "kk_sequence_singleOrNull"
            case .count: "kk_sequence_count"
            }
        }
    }

    public struct Decision: Equatable, Sendable {
        public let action: Action
        public let terminal: Terminal?
    }

    public static func decision(_ input: Input) -> Decision? {
        let calleeBytes = Array(input.calleeName.utf8)
        let declarationBytes = Array((input.declarationFQName ?? "").utf8)
        let encodedNames = calleeBytes + [0] + declarationBytes
        let receiverKind: UInt64 = switch input.receiver {
        case .notSequence: 0
        case .runtimeBox: 1
        case .sourceObject: 2
        case .unknown: 3
        }
        guard input.argumentCount >= 0,
              let words = LeanParser.sequenceTerminalPlan(
                  names: encodedNames,
                  hasResolvedSymbol: input.hasResolvedSymbol,
                  isFunctionSymbol: input.isFunctionSymbol,
                  sourceBackedSymbol: input.sourceBackedSymbol,
                  hasReceiver: input.hasReceiver,
                  receiverKind: receiverKind,
                  argumentCount: input.argumentCount
              ),
              words.count == 2,
              let action = Action(rawValue: words[0])
        else { return nil }
        let terminal = words[1] == 0 ? nil : Terminal(rawValue: words[1])
        guard words[1] == 0 || terminal != nil else { return nil }
        return Decision(action: action, terminal: terminal)
    }

    public static func authoritativeDecision(_ input: Input) -> Decision {
        requireLeanResult(decision(input))
    }
}
