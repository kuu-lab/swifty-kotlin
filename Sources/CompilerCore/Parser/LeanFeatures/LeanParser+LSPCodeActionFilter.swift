package enum LeanLSPCodeActionFilter {
    package typealias Position = (line: Int, character: Int)
    package typealias Range = (start: Position, end: Position)
    package typealias Diagnostic = (range: Range, code: String?)

    package static func acceptsRequestRange(_ range: Range, documentEnd: Position) -> Bool {
        requireLeanResult(LeanParser.bindings?.scalars.lspCodeActionRequestRange.call(LSPCodeActionRequestRangeInput(
            startLine: positionWord(range.start.line),
            startCharacter: positionWord(range.start.character),
            endLine: positionWord(range.end.line),
            endCharacter: positionWord(range.end.character),
            documentEndLine: positionWord(documentEnd.line),
            documentEndCharacter: positionWord(documentEnd.character)
        ))).accepted
    }

    package static func matchingDiagnostics(
        request: Range,
        candidates: [Diagnostic],
        context: [Diagnostic]
    ) -> [Int] {
        guard !candidates.isEmpty else { return [] }
        var codes: [String: UInt64] = [:]
        var words: [UInt64] = []
        words.reserveCapacity(5 * (candidates.count + context.count))
        for diagnostics in [candidates, context] {
            for (range, code) in diagnostics {
                words.append(positionWord(range.start.line))
                words.append(positionWord(range.start.character))
                words.append(positionWord(range.end.line))
                words.append(positionWord(range.end.character))
                let codeID = code.map { codes[$0, default: UInt64(codes.count) + 1] } ?? 0
                if let code {
                    codes[code] = codeID
                }
                words.append(codeID)
            }
        }

        let result = requireLeanResult(LeanParser.runScan(LSPCodeActionDiagnosticsInput(
            words: words,
            candidateCount: UInt64(candidates.count),
            startLine: positionWord(request.start.line),
            startCharacter: positionWord(request.start.character),
            endLine: positionWord(request.end.line),
            endCharacter: positionWord(request.end.character)
        )))
        precondition(result.valid)
        return result.indices.map(Int.init)
    }

    package static func matchingKinds(_ kinds: [String], only: [String]?) -> [Int] {
        guard !kinds.isEmpty else { return [] }
        var characters: [Character: UInt64] = [:]
        var words: [UInt64] = []
        func append(_ spelling: String) {
            let lengthIndex = words.count
            words.append(0)
            for character in spelling {
                let id = characters[character, default: UInt64(characters.count)]
                characters[character] = id
                words.append(id)
            }
            words[lengthIndex] = UInt64(words.count - lengthIndex - 1)
        }

        for kind in kinds {
            append(kind)
        }
        for requested in only ?? [] {
            append(requested)
            // Form the dotted spelling before encoding to preserve Swift's grapheme boundaries.
            append(requested + ".")
        }

        let result = requireLeanResult(LeanParser.runScan(LSPCodeActionKindsInput(
            words: words,
            candidateCount: UInt64(kinds.count)
        )))
        precondition(result.valid)
        return result.indices.map(Int.init)
    }

    private static func positionWord(_ value: Int) -> UInt64 {
        UInt64(bitPattern: Int64(value)) ^ (1 << 63)
    }
}
