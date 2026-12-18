import Foundation

extension LeanParser {
    /// Cached resolution of the generated scalar binding used by the authoritative KIR planner.
    private static let comparableCharCompareToScalarBinding: ComparableCharCompareToScalar? = {
        ComparableCharCompareToScalar(resolve: resolveFeatureSymbol)
    }()

    static func comparableCharCompareToDecision(
        singleArgument: Bool,
        compareToName: Bool,
        knownComparableCallee: Bool,
        receiverShape: LeanBindings.ComparableCharCompareTo.ReceiverShape,
        receiverNonEscaping: Bool,
        safeCall: Bool,
        receiverNullable: Bool
    ) -> ComparableCharCompareToResult? {
        comparableCharCompareToScalarBinding?.call(
            ComparableCharCompareToInput(
                singleArgument: singleArgument,
                compareToName: compareToName,
                knownComparableCallee: knownComparableCallee,
                receiverShape: receiverShape,
                receiverNonEscaping: receiverNonEscaping,
                safeCall: safeCall,
                receiverNullable: receiverNullable
            )
        )
    }
}

extension LeanParser {
    static func comparableCharComponents(
        bytes: [UInt8],
        candidateCount: Int,
        edgeCount: Int,
        badCount: Int
    ) -> [Int]? {
        guard let result = runScan(ComparableCharComponentsInput(
            bytes: bytes,
            candidateCount: UInt64(candidateCount),
            edgeCount: UInt64(edgeCount),
            badCount: UInt64(badCount)
        ), capacityBoost: candidateCount + 1), !result.words.isEmpty else { return nil }
        guard result.words[0] <= UInt64(Int.max), result.words.count == Int(result.words[0]) + 1 else { return nil }
        var seen: Set<Int> = []
        var indices: [Int] = []
        indices.reserveCapacity(Int(result.words[0]))
        for word in result.words.dropFirst() {
            guard word <= UInt64(Int.max), Int(word) < candidateCount, seen.insert(Int(word)).inserted else { return nil }
            indices.append(Int(word))
        }
        return indices
    }
}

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
