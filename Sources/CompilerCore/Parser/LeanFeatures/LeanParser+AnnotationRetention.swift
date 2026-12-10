import Foundation

extension LeanParser {
    private static let annotationRetentionEntry = featureSymbol(
        "kswiftk_lean_batch_annotation_retention", as: LeanBatchCall.EntryPoint.self
    )

    static func annotationRetentionKind(_ argument: String) -> AnnotationRetentionKind {
        retentionDecision(for: argument, imports: [0]).kind
    }

    static func canonicalAnnotationRetentionArguments(
        _ arguments: [String], imports: [ImportDecl], interner: StringInterner
    ) -> [String] {
        guard !arguments.isEmpty, !imports.isEmpty else { return arguments }
        var importWords = [UInt64(imports.count)]
        for entryImport in imports {
            let visibleName = (entryImport.alias ?? entryImport.path.last).map(interner.resolve) ?? ""
            appendRetentionSpelling(visibleName.precomposedStringWithCanonicalMapping, to: &importWords)
            importWords.append(UInt64(entryImport.path.count))
            for component in entryImport.path {
                appendRetentionSpelling(interner.resolve(component).precomposedStringWithCanonicalMapping, to: &importWords)
            }
        }
        return arguments.map { argument in
            retentionDecision(for: argument, imports: importWords).replacement ?? argument
        }
    }

    private static func retentionDecision(
        for argument: String, imports: [UInt64]
    ) -> (kind: AnnotationRetentionKind, replacement: String?) {
        let normalized = argument.precomposedStringWithCanonicalMapping
        var input: [UInt64] = []
        appendRetentionSpelling(normalized, to: &input)
        input.append(contentsOf: imports)
        let output = requireLeanResult(try? LeanBatchCall.invoke(
            annotationRetentionEntry, input: input, outputCapacity: 64
        ).get())
        precondition(output.count >= 2, "Invalid Lean annotation retention result")
        let kind: AnnotationRetentionKind
        switch output[0] {
        case 0: kind = .runtime
        case 1: kind = .source
        case 2: kind = .binary
        default: preconditionFailure("Invalid Lean annotation retention kind")
        }
        guard output.count > 2 else { return (kind, nil) }

        let prefixLength = requireLeanResult(Int(exactly: output[1]))
        let scalars = normalized.unicodeScalars
        let end = requireLeanResult(scalars.index(scalars.startIndex, offsetBy: prefixLength, limitedBy: scalars.endIndex))
        let suffix = String(decoding: output.dropFirst(2).map { requireLeanResult(UInt8(exactly: $0)) }, as: UTF8.self)
        return (kind, argument.prefix(normalized[..<end].count) + suffix)
    }

    private static func appendRetentionSpelling(_ text: String, to words: inout [UInt64]) {
        words.append(UInt64(text.unicodeScalars.count))
        for character in text {
            let scalars = character.unicodeScalars
            for scalar in scalars {
                var word = UInt64(scalar.value)
                if scalars.count > 1, scalar == "=" || scalar == "." || scalar == "(" || scalar == ")" {
                    word |= 0x200000
                }
                if CharacterSet.whitespacesAndNewlines.contains(scalar) { word |= 0x400000 }
                words.append(word)
            }
        }
    }
}
