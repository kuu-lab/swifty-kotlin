extension LeanParser {
    private typealias ScanLocalDeclarationTail = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, UnsafeMutablePointer<Int>
    ) -> UInt64

    private static let scanLocalDeclarationTailEntry = featureSymbol(
        "kswiftk_lean_parser_local_declaration_tail", as: ScanLocalDeclarationTail.self
    )

    private static let readLocalDeclarationTailToken: ReadToken = { state, index in
        let buffer = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard buffer.indices.contains(index) else { return TokenCode.eof.rawValue }
        return tokenCode(buffer[index].kind).rawValue
    }

    struct LocalDeclarationTail {
        let annotation: (tokens: Range<Int>, diagnosticIndex: Int)?
        let initializerStart: Int?
        let isDelegated: Bool
    }

    static func localDeclarationTail(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> LocalDeclarationTail? {
        guard !tokens.isEmpty else {
            return LocalDeclarationTail(annotation: nil, initializerStart: nil, isDelegated: false)
        }
        guard let scan = scanLocalDeclarationTailEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let plan: LocalDeclarationTail? = withUnsafeTemporaryAllocation(of: Int.self, capacity: 4) { indices in
            indices.initialize(repeating: -1)
            let delegated = tokens.withUnsafeBufferPointer { buffer in
                withUnsafePointer(to: buffer) { state in
                    scan(
                        UnsafeMutableRawPointer(mutating: state), readLocalDeclarationTailToken,
                        buffer.count, indices.baseAddress!
                    )
                }
            }
            let typeStart = indices[0]
            let typeEnd = indices[1]
            let diagnostic = indices[2]
            let marker = indices[3]
            let count = tokens.count
            guard delegated <= 1, (0...count).contains(marker), marker < count || delegated == 0 else { return nil }

            let offset = tokens.startIndex
            let annotation: (Range<Int>, Int)?
            if diagnostic == count {
                guard typeStart == count, typeEnd == count else { return nil }
                annotation = nil
            } else {
                guard (1...count).contains(typeStart), (typeStart...count).contains(typeEnd),
                      (0..<count).contains(diagnostic)
                else { return nil }
                annotation = ((offset + typeStart)..<(offset + typeEnd), offset + diagnostic)
            }
            return LocalDeclarationTail(
                annotation: annotation,
                initializerStart: marker == count ? nil : offset + marker + 1,
                isDelegated: delegated == 1
            )
        }
        if plan == nil { reportUnavailable(diagnostics, at: tokens.first?.range) }
        return plan
    }
}
