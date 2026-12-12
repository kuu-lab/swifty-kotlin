import Foundation

extension LeanParser {
    static func whenBranchBodyDelimiterWord(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lParen): return 1 << 0
        case .symbol(.rParen): return 1 << 1
        case .symbol(.lBracket): return 1 << 2
        case .symbol(.rBracket): return 1 << 3
        case .symbol(.lBrace): return 1 << 4
        case .symbol(.rBrace): return 1 << 5
        case .templateExprStart: return 1 << 6
        case .templateExprEnd: return 1 << 7
        default: return 0
        }
    }

    static func whenBranchBodyConsumedCount(_ tokens: ArraySlice<Token>, bodyEndOffset: Int) -> Int {
        var input = [UInt64(bitPattern: Int64(bodyEndOffset))]
        input.reserveCapacity(1 + 2 * tokens.count)
        for token in tokens {
            input.append(UInt64(bitPattern: Int64(token.range.start.offset)))
            input.append(whenBranchBodyDelimiterWord(token.kind))
        }
        guard let result = runScan(WhenBranchBodyConsumedInput(words: input)),
              result.consumed <= UInt64(tokens.count)
        else {
            preconditionFailure("Invalid Lean when branch body consumed count")
        }
        return Int(result.consumed)
    }

    /// Runs the Lean `when` branch-body end scan.
    /// Input words: `[count, word...]`; returns the zero-based end offset in
    /// the supplied token suffix.
    static func whenBranchBodyEnd(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(WhenBranchBodyEndInput(words: Array(input.dropFirst()))) else { return nil }
        return result.endOffset
    }
}

extension LeanParser {
    static func whenBranchHeader(_ input: [UInt64]) -> Bool? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(WhenBranchHeaderInput(words: Array(input.dropFirst()))) else { return nil }
        guard result.accept <= 1 else { return nil }
        return result.accept == 1
    }
}

extension LeanParser {
    private static func sortedUnique(_ values: [UInt64]) -> [UInt64] {
        let sorted = values.sorted()
        var unique: [UInt64] = []
        unique.reserveCapacity(sorted.count)
        for value in sorted where unique.last != value {
            unique.append(value)
        }
        return unique
    }

    static func whenCoverage(candidates: [UInt64], covered: [UInt64], hasElse: Bool) -> Bool? {
        let candidates = sortedUnique(candidates)
        let covered = sortedUnique(covered)
        var stream: [UInt64] = [UInt64(candidates.count)]
        stream.append(contentsOf: candidates)
        stream.append(UInt64(covered.count))
        stream.append(contentsOf: covered)
        guard let result = runScan(WhenCoverageInput(words: stream, hasElse: hasElse ? 1 : 0)) else { return nil }
        return result.exhaustive == 1
    }
}

enum WhenCoverageInputKind: UInt8, CaseIterable {
    case other = 0
    case booleanLiteral = 1
    case nullLiteral = 2
    case nameReference = 3
    case zeroArgumentMemberCall = 4
    case isCheck = 5
}

struct WhenCoverageInputActions: OptionSet {
    let rawValue: UInt8

    init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    static let trueCase = Self(rawValue: 1)
    static let falseCase = Self(rawValue: 2)
    static let nullCase = Self(rawValue: 4)
    static let symbolName = Self(rawValue: 8)
    static let positiveTypeCheck = Self(rawValue: 16)
    static let negatedTypeCheck = Self(rawValue: 32)
}

extension LeanParser {
    private static let whenCoverageInputSelectionEntry = featureSymbol(
        "kswiftk_lean_parser_when_coverage_input_selection",
        as: WhenCoverageInputSelection.self
    )

    private typealias WhenCoverageInputSelection = @convention(c) (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) -> Int32

    static func whenCoverageInputActions(
        kind: WhenCoverageInputKind,
        valueIsTrue: Bool = false,
        conditionTypeIsBoolean: Bool = false,
        checksSubject: Bool = false,
        hasTargetType: Bool = false,
        isNegated: Bool = false,
        isGuarded: Bool = false
    ) -> WhenCoverageInputActions? {
        guard let selection = whenCoverageInputSelectionEntry else { return nil }
        let result = selection(
            kind.rawValue,
            valueIsTrue ? 1 : 0,
            conditionTypeIsBoolean ? 1 : 0,
            checksSubject ? 1 : 0,
            hasTargetType ? 1 : 0,
            isNegated ? 1 : 0,
            isGuarded ? 1 : 0
        )
        guard (0 ... Int32(UInt8.max)).contains(result) else { return nil }
        return WhenCoverageInputActions(rawValue: UInt8(result))
    }
}
