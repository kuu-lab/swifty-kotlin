import Foundation

extension BinaryOp {
    fileprivate var leanCode: UInt8 {
        switch self {
        case .add: 1
        case .subtract: 2
        case .multiply: 3
        case .divide: 4
        case .modulo: 5
        case .equal: 6
        case .notEqual: 7
        case .identityEqual: 8
        case .notIdentityEqual: 9
        case .lessThan: 10
        case .lessOrEqual: 11
        case .greaterThan: 12
        case .greaterOrEqual: 13
        case .logicalAnd: 14
        case .logicalOr: 15
        case .elvis: 16
        case .rangeTo: 17
        case .rangeUntil: 18
        case .downTo: 19
        case .step: 20
        case .bitwiseAnd: 21
        case .bitwiseOr: 22
        case .bitwiseXor: 23
        case .shl: 24
        case .shr: 25
        case .ushr: 26
        }
    }

    fileprivate init?(leanCode: UInt8) {
        switch leanCode {
        case 1: self = .add
        case 2: self = .subtract
        case 3: self = .multiply
        case 4: self = .divide
        case 5: self = .modulo
        case 6: self = .equal
        case 7: self = .notEqual
        case 8: self = .identityEqual
        case 9: self = .notIdentityEqual
        case 10: self = .lessThan
        case 11: self = .lessOrEqual
        case 12: self = .greaterThan
        case 13: self = .greaterOrEqual
        case 14: self = .logicalAnd
        case 15: self = .logicalOr
        case 16: self = .elvis
        case 17: self = .rangeTo
        case 18: self = .rangeUntil
        case 19: self = .downTo
        case 20: self = .step
        case 21: self = .bitwiseAnd
        case 22: self = .bitwiseOr
        case 23: self = .bitwiseXor
        case 24: self = .shl
        case 25: self = .shr
        case 26: self = .ushr
        default: return nil
        }
    }
}

extension LeanParser {

    private static let binaryOperatorScalarBinding: BinaryOperatorScalar? = {
        BinaryOperatorScalar(resolve: resolveFeatureSymbol)
    }()
    private static let binaryPrecedenceScalarBinding: BinaryPrecedenceScalar? = {
        BinaryPrecedenceScalar(resolve: resolveFeatureSymbol)
    }()
    private static let binaryRightAssociativeScalarBinding: BinaryRightAssociativeScalar? = {
        BinaryRightAssociativeScalar(resolve: resolveFeatureSymbol)
    }()

    private static func binaryInputCode(_ token: Token?) -> (UInt8, UInt8) {
        guard let token else { return (20, 0) }
        switch token.kind {
        case .symbol(.plus): return (1, 0)
        case .symbol(.minus): return (2, 0)
        case .symbol(.star): return (3, 0)
        case .symbol(.slash): return (4, 0)
        case .symbol(.percent): return (5, 0)
        case .symbol(.equalEqual): return (6, 0)
        case .symbol(.bangEqual): return (7, 0)
        case .symbol(.tripleEqual): return (8, 0)
        case .symbol(.notTripleEqual): return (9, 0)
        case .symbol(.lessThan): return (10, 0)
        case .symbol(.lessOrEqual): return (11, 0)
        case .symbol(.greaterThan): return (12, 0)
        case .symbol(.greaterOrEqual): return (13, 0)
        case .symbol(.ampAmp): return (14, 0)
        case .symbol(.barBar): return (15, 0)
        case .symbol(.questionColon): return (16, 0)
        case .symbol(.dotDot): return (17, 0)
        case .symbol(.dotDotLt): return (18, 0)
        case .eof: return (20, 0)
        case .identifier:
            return (19, 0)
        default:
            return (0, 0)
        }
    }

    static func binaryOperator(at token: Token?, identifierCode: UInt8, diagnostics: DiagnosticEngine?) -> BinaryOp? {
        var (tokenCode, nameCode) = binaryInputCode(token)
        if tokenCode == 19 { nameCode = identifierCode }
        guard let result = binaryOperatorScalarBinding?.call(
            BinaryOperatorInput(token: tokenCode, identifier: nameCode)
        )?.operatorCode else {
            reportUnavailable(diagnostics, at: token?.range)
            return nil
        }
        guard result != UInt8.max, let op = BinaryOp(leanCode: result) else { return nil }
        return op
    }

    static func binaryPrecedence(of op: BinaryOp, diagnostics: DiagnosticEngine?) -> Int? {
        guard let result = binaryPrecedenceScalarBinding?.call(
            BinaryPrecedenceInput(operator: op.leanCode)
        )?.precedence else {
            reportUnavailable(diagnostics, at: nil)
            return nil
        }
        guard result != UInt8.max else { return nil }
        return Int(result)
    }

    static func binaryIsRightAssociative(_ op: BinaryOp, diagnostics: DiagnosticEngine?) -> Bool {
        guard let result = binaryRightAssociativeScalarBinding?.call(
            BinaryRightAssociativeInput(operator: op.leanCode)
        )?.rightAssociative else {
            reportUnavailable(diagnostics, at: nil)
            return false
        }
        return result == 1
    }
}
