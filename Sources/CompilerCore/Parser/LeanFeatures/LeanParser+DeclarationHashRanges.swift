struct DeclarationHashInput {
    let range: SourceRange
    let function: FunDecl?

    fileprivate func encode(into words: inout [UInt64]) {
        let bodyRange: SourceRange?
        switch function?.body {
        case let .block(_, range), let .expr(_, range): bodyRange = range
        case .unit, nil: bodyRange = nil
        }
        words.append(UInt64(bitPattern: Int64(range.start.offset)))
        words.append(UInt64(bitPattern: Int64(range.end.offset)))
        words.append(UInt64(bitPattern: Int64(bodyRange?.start.offset ?? 0)))
        words.append(UInt64(bitPattern: Int64(bodyRange?.end.offset ?? 0)))
        words.append(bodyRange == nil ? 0 : 1)
        words.append(function?.body.isExpressionBody == true ? 1 : 0)
        words.append(function?.isScriptEntryPoint == true ? 1 : 0)
        words.append(function?.isInline == true ? 1 : 0)
        words.append(function?.returnType == nil ? 0 : 1)
    }
}

struct DeclarationHashPlan {
    let whole: Range<Int>
    let body: Range<Int>
    let signaturePrefix: Range<Int>
    let signatureSuffix: Range<Int>
    let appendBodyToSignature: Bool
}

extension LeanParser {
    private static let declarationHashRangesEntry = featureSymbol(
        "kswiftk_lean_parser_declaration_hash_ranges", as: WordPlan.self
    )

    static func declarationHashRanges(
        _ declarations: [DeclarationHashInput], sourceLength: Int
    ) -> [DeclarationHashPlan]? {
        guard !declarations.isEmpty else { return [] }
        guard let entry = declarationHashRangesEntry else { return nil }
        let wordCount = declarations.count * 9
        var input = [UInt64(sourceLength)]
        input.reserveCapacity(wordCount + 1)
        for declaration in declarations {
            declaration.encode(into: &input)
        }
        var output = Array(repeating: UInt64(0), count: wordCount)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written == UInt64(wordCount) else { return nil }

        func span(at index: Int) -> Range<Int>? {
            let start = output[index]
            let end = output[index + 1]
            guard start <= end, end <= UInt64(sourceLength) else { return nil }
            return Int(start) ..< Int(end)
        }

        var plans: [DeclarationHashPlan] = []
        plans.reserveCapacity(declarations.count)
        for index in stride(from: 0, to: wordCount, by: 9) {
            guard let whole = span(at: index),
                  let body = span(at: index + 2),
                  let signaturePrefix = span(at: index + 4),
                  let signatureSuffix = span(at: index + 6),
                  output[index + 8] <= 1
            else { return nil }
            plans.append(DeclarationHashPlan(
                whole: whole, body: body, signaturePrefix: signaturePrefix,
                signatureSuffix: signatureSuffix, appendBodyToSignature: output[index + 8] == 1
            ))
        }
        return plans
    }
}
