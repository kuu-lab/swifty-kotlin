extension LeanParser {
    private typealias ScanLocalFunctionHeaderTail = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int, UInt8, UnsafeMutablePointer<Int>
    ) -> UInt64

    private static let localFunctionHeaderTailEntry = featureSymbol(
        "kswiftk_lean_parser_local_function_header_tail", as: ScanLocalFunctionHeaderTail.self
    )

    private static let readLocalFunctionHeaderToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        let kind = tokens[index].kind
        let code: TokenCode = kind == .softKeyword(.where) ? .whereKeyword : tokenCode(kind)
        return code.rawValue | (TypeRefParserCore.isTypeLikeNameToken(kind) ? 512 : 0)
    }

    static func localFunctionHeaderTail(
        in tokens: [Token], from start: Int, allowsWhereClause: Bool, diagnostics: DiagnosticEngine?
    ) -> (returnTypeEnd: Int, bodyStart: Int)? {
        guard start < tokens.endIndex else { return (start, start) }
        let kind = tokens[start].kind
        guard kind == .symbol(.colon) || (allowsWhereClause && kind == .softKeyword(.where)) else {
            return (start, start)
        }
        guard let scan = localFunctionHeaderTailEntry else {
            reportUnavailable(diagnostics, at: tokens[start].range)
            return nil
        }
        var returnTypeEnd = start
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scan(
                    UnsafeMutableRawPointer(mutating: state), readLocalFunctionHeaderToken,
                    buffer.count, start, allowsWhereClause ? 1 : 0, &returnTypeEnd
                )
            }
        }
        guard let bodyStart = Int(exactly: result),
              (start ... tokens.endIndex).contains(returnTypeEnd),
              (returnTypeEnd ... tokens.endIndex).contains(bodyStart)
        else {
            reportUnavailable(diagnostics, at: tokens[start].range)
            return nil
        }
        return (returnTypeEnd, bodyStart)
    }
}
