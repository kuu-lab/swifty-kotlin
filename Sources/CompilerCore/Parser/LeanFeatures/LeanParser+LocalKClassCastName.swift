extension LeanParser {
    static func localKClassCastOwner(
        for target: SemanticSymbol,
        range: SourceRange,
        anonymous: Bool,
        symbols: SymbolTable
    ) -> (id: SymbolID, ordinal: UInt64)? {
        var words: [UInt64] = [0]
        func appendDeclaration(
            _ id: SymbolID, parent: SymbolID, range: SourceRange, callable: Bool, anonymous: Bool
        ) {
            words.append(UInt64(bitPattern: Int64(id.rawValue)))
            words.append(UInt64(bitPattern: Int64(parent.rawValue)))
            words.append(UInt64(bitPattern: Int64(range.start.file.rawValue)))
            words.append(UInt64(bitPattern: Int64(range.start.offset)))
            words.append(UInt64(bitPattern: Int64(range.end.offset)))
            words.append(callable ? 1 : 0)
            words.append(anonymous ? 1 : 0)
        }

        appendDeclaration(target.id, parent: .invalid, range: range, callable: false, anonymous: anonymous)
        for candidate in symbols.allSymbols() {
            guard let candidateRange = candidate.declSite,
                  candidateRange.start.file == range.start.file else {
                continue
            }
            let callable = candidate.kind == .function || candidate.kind == .constructor
            let anonymousSibling = anonymous && symbols.isObjectLiteralSynthetic(candidate.id)
            guard callable || anonymousSibling else { continue }
            appendDeclaration(
                candidate.id,
                parent: callable ? symbols.parentSymbol(for: candidate.id) ?? .invalid : .invalid,
                range: candidateRange,
                callable: callable,
                anonymous: anonymousSibling
            )
        }

        let output = requireLeanResult(runScan(LocalKClassCastNameInput(words: words))).output
        if output == [1] { return nil }
        precondition(output.count == 3 && output[0] == 0, "Invalid Lean KClass cast owner")
        return (SymbolID(rawValue: Int32(Int64(bitPattern: output[1]))), output[2])
    }

    static func renderLocalKClassCastName(owner: [String], name: String, ordinal: UInt64) -> String? {
        var words: [UInt64] = [1, ordinal, UInt64(owner.count)]
        for component in owner {
            words.append(UInt64(component.utf8.count))
            words.append(contentsOf: component.utf8.lazy.map(UInt64.init))
        }
        words.append(UInt64(name.utf8.count))
        words.append(contentsOf: name.utf8.lazy.map(UInt64.init))

        let output = requireLeanResult(runScan(LocalKClassCastNameInput(words: words))).output
        if output == [1] { return nil }
        precondition(output.first == 0, "Invalid Lean KClass cast name")
        return String(decoding: output.dropFirst().map(UInt8.init), as: UTF8.self)
    }
}
