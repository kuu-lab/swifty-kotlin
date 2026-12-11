// The raw values match ParserProofs.Runtime.ComparableCharEscape.
enum ComparableCharUseKind: UInt64, CaseIterable {
    case value = 0
    case statement = 1
    case memberReceiver = 2
    case equalOperand = 3
    case notEqualOperand = 4
    case lessThanOperand = 5
    case lessOrEqualOperand = 6
    case greaterThanOperand = 7
    case greaterOrEqualOperand = 8
    case otherBinaryOperand = 9
    case typeSubject = 10
    case whenSubject = 11
    case copySource = 12
    case assignmentValue = 13
    case compoundAssignment = 14

    init(binaryOp: BinaryOp) {
        switch binaryOp {
        case .equal: self = .equalOperand
        case .notEqual: self = .notEqualOperand
        case .lessThan: self = .lessThanOperand
        case .lessOrEqual: self = .lessOrEqualOperand
        case .greaterThan: self = .greaterThanOperand
        case .greaterOrEqual: self = .greaterOrEqualOperand
        default: self = .otherBinaryOperand
        }
    }
}

struct ComparableCharUseFlags: OptionSet {
    let rawValue: UInt64

    static let namedCompareTo = Self(rawValue: 1 << 0)
    static let singleArgument = Self(rawValue: 1 << 1)
    static let candidateTarget = Self(rawValue: 1 << 2)
    static let charValue = Self(rawValue: 1 << 3)
}

enum ComparableCharEscapeDecision: UInt64 {
    case ignore = 0
    case box = 1
    case copy = 2
}

struct ComparableCharUse {
    let kind: ComparableCharUseKind
    let flags: ComparableCharUseFlags
    let depth: UInt64
    let declarationDepth: UInt64

    init(kind: ComparableCharUseKind, flags: ComparableCharUseFlags = [], depth: UInt64 = 0, declarationDepth: UInt64 = 0) {
        self.kind = kind
        self.flags = flags
        self.depth = depth
        self.declarationDepth = declarationDepth
    }

    var legacyDecision: ComparableCharEscapeDecision {
        let captured = depth > declarationDepth
        return switch kind {
        case .assignmentValue:
            flags.contains(.charValue) ? .ignore : .box
        case .copySource:
            flags.contains(.candidateTarget) && !captured ? .copy : .box
        case .value, .otherBinaryOperand, .compoundAssignment:
            .box
        case .memberReceiver:
            flags.contains([.namedCompareTo, .singleArgument]) && !captured ? .ignore : .box
        case .statement, .equalOperand, .notEqualOperand, .lessThanOperand, .lessOrEqualOperand,
             .greaterThanOperand, .greaterOrEqualOperand, .typeSubject, .whenSubject:
            captured ? .box : .ignore
        }
    }
}

extension LeanParser {
    static func classifyComparableCharUses(_ uses: [ComparableCharUse]) -> [ComparableCharEscapeDecision]? {
        guard !uses.isEmpty else { return [] }
        let inputs = uses.map { use in
            ComparableCharEscapeInput(
                kind: use.kind.rawValue,
                flags: use.flags.rawValue,
                depth: use.depth,
                declarationDepth: use.declarationDepth
            )
        }
        guard let results = runWordBatch(inputs) else { return nil }
        var decisions: [ComparableCharEscapeDecision] = []
        decisions.reserveCapacity(results.count)
        for result in results {
            guard let decision = ComparableCharEscapeDecision(rawValue: result.decision) else { return nil }
            decisions.append(decision)
        }
        return decisions
    }
}
