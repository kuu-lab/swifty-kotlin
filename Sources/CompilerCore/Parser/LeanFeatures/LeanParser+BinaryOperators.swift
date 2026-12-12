import Foundation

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
            BinaryPrecedenceInput(op: op.leanCode)
        )?.precedence else {
            reportUnavailable(diagnostics, at: nil)
            return nil
        }
        guard result != UInt8.max else { return nil }
        return Int(result)
    }

    static func binaryIsRightAssociative(_ op: BinaryOp, diagnostics: DiagnosticEngine?) -> Bool {
        guard let result = binaryRightAssociativeScalarBinding?.call(
            BinaryRightAssociativeInput(op: op.leanCode)
        )?.rightAssociative else {
            reportUnavailable(diagnostics, at: nil)
            return false
        }
        return result == 1
    }
}
