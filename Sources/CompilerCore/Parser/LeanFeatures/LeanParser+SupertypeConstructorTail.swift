import Foundation

extension LeanParser {
    private static let supertypeConstructorTailEntry = featureSymbol(
        "kswiftk_lean_parser_supertype_constructor_tail", as: ScanSupertypeConstructorTail.self
    )

    private typealias ScanSupertypeConstructorTail = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    private static let readSupertypeConstructorToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard index >= 0, index < reader.count else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(reader[index].kind).rawValue
    }

    enum SupertypeConstructorTail: Equatable {
        case typeOnly
        case call(arguments: Range<Int>)
    }

    /// Scans the tokens following a supertype's type reference. Returns
    /// `.typeOnly` when nothing follows, `.call` when a balanced constructor
    /// parenthesis group is followed only by semicolons, and `nil` otherwise
    /// (or when the Lean scan is unavailable).
    static func scanSupertypeConstructorTail(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> SupertypeConstructorTail? {
        guard let scanCall = supertypeConstructorTailEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scanCall(
                    UnsafeMutableRawPointer(mutating: state), readSupertypeConstructorToken,
                    buffer.count, 0
                )
            }
        }
        switch result {
        case 0: return nil
        case 1: return .typeOnly
        default:
            guard let close = Int(exactly: result - 2), close > 0, close < tokens.count else {
                reportUnavailable(diagnostics, at: tokens.first?.range)
                return nil
            }
            return .call(arguments: (tokens.startIndex + 1)..<(tokens.startIndex + close))
        }
    }
}
