import Foundation

extension LeanParser {
    struct ASTDeclarationModifierPrefixScan: Equatable {
        let stopIndex: Int
        let modifierIndices: [Int]
        let repeatedIndices: [Int]
        let targetIndex: Int?
    }

    private enum PrefixTokenClass: UInt64 {
        case other = 0
        case openAngle = 1
        case closeAngle = 2
        case openParen = 3
        case closeParen = 4
        case openBracket = 5
        case closeBracket = 6
        case openBrace = 7
        case closeBrace = 8
        case templateStart = 9
        case templateEnd = 10
        case dot = 11
        case funKeyword = 12
        case classKeyword = 13
        case objectKeyword = 14
        case interfaceKeyword = 15
        case valKeyword = 16
        case varKeyword = 17
        case typealiasKeyword = 18
    }

    // Word layout: token class in bits 0...7, hard-keyword identity in bits
    // 8...15, and the declaration-modifier bit at bit 16. Soft keywords have
    // no hard-keyword identity, matching the legacy scan's `.keyword` checks.
    private static func astDeclarationModifierPrefixWord(for token: Token) -> UInt64 {
        let tokenClass: PrefixTokenClass = switch token.kind {
        case .symbol(.lessThan): .openAngle
        case .symbol(.greaterThan): .closeAngle
        case .symbol(.lParen): .openParen
        case .symbol(.rParen): .closeParen
        case .symbol(.lBracket): .openBracket
        case .symbol(.rBracket): .closeBracket
        case .symbol(.lBrace): .openBrace
        case .symbol(.rBrace): .closeBrace
        case .templateExprStart: .templateStart
        case .templateExprEnd: .templateEnd
        case .symbol(.dot): .dot
        case .keyword(.fun): .funKeyword
        case .keyword(.class): .classKeyword
        case .keyword(.object): .objectKeyword
        case .keyword(.interface): .interfaceKeyword
        case .keyword(.val): .valKeyword
        case .keyword(.var): .varKeyword
        case .keyword(.typealias): .typealiasKeyword
        default: .other
        }
        var word = tokenClass.rawValue
        if case let .keyword(keyword) = token.kind,
           let keywordIndex = Keyword.allCases.firstIndex(of: keyword)
        {
            word |= UInt64(keywordIndex + 1) << 8
            if BuildASTPhase.modifier(for: keyword) != nil {
                word |= 1 << 16
            }
        }
        return word
    }

    private static func astDeclarationModifierTargetCode(_ target: Keyword?) -> UInt64 {
        guard let target,
              let keywordIndex = Keyword.allCases.firstIndex(of: target)
        else { return 0 }
        return UInt64(keywordIndex + 1)
    }

    static func scanASTDeclarationModifierPrefix(
        _ tokens: [Token], target: Keyword? = nil
    ) -> ASTDeclarationModifierPrefixScan? {
        let input = ASTDeclarationModifierPrefixInput(
            words: tokens.map(astDeclarationModifierPrefixWord(for:)),
            target: astDeclarationModifierTargetCode(target)
        )
        guard let result = runScan(input),
              let stopIndex = Int(exactly: result.stopIndex),
              stopIndex <= tokens.count,
              let modifierCount = Int(exactly: result.modifierCount),
              let repeatedCount = Int(exactly: result.repeatedCount),
              result.indices.count == modifierCount + repeatedCount
        else { return nil }

        let indices = result.indices.compactMap(Int.init(exactly:))
        guard indices.count == result.indices.count,
              indices.allSatisfy({ tokens.indices.contains($0) })
        else { return nil }

        let targetIndex: Int?
        if result.targetIndexPlusOne == 0 {
            targetIndex = nil
        } else {
            guard let encodedTarget = Int(exactly: result.targetIndexPlusOne),
                  encodedTarget > 0,
                  tokens.indices.contains(encodedTarget - 1)
            else { return nil }
            targetIndex = encodedTarget - 1
        }

        return ASTDeclarationModifierPrefixScan(
            stopIndex: stopIndex,
            modifierIndices: Array(indices.prefix(modifierCount)),
            repeatedIndices: Array(indices.dropFirst(modifierCount)),
            targetIndex: targetIndex
        )
    }
}

extension LeanParser {
    static func astModifierPlan(_ input: [UInt64]) -> [UInt64]? {
        let occurrenceCount = input.count - 1
        guard occurrenceCount > 0, occurrenceCount <= Int.max / 6 else { return nil }
        guard let result = runScan(
            ASTModifiersInput(words: Array(input.dropFirst()), site: input[0]),
            capacityBoost: occurrenceCount * 6
        ) else { return nil }
        guard result.status == 0 else { return nil }
        return Array(result.triples)
    }
}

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

extension LeanParser {
    private typealias DeclarationIdentifierSpans = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<Int>?

    private static let declarationIdentifierSpans = featureSymbol(
        "kswiftk_lean_parser_declaration_identifier_spans", as: DeclarationIdentifierSpans.self
    )

    static func declarationIdentifiers(in data: Data) -> Set<String>? {
        guard let declarationIdentifierSpans else { return nil }
        return data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            let bytes = buffer.bindMemory(to: UInt8.self)
            var count = 0
            guard let spans = declarationIdentifierSpans(bytes.baseAddress, bytes.count, &count) else { return nil }
            defer { free(spans) }
            guard 0 <= count, count <= bytes.count else { return nil }

            var result = Set<String>()
            for index in 0 ..< count {
                let start = spans[2 * index]
                let end = spans[2 * index + 1]
                guard 0 <= start, start <= end, end <= bytes.count else { return nil }
                result.insert(String(decoding: bytes[start ..< end], as: UTF8.self))
            }
            return result
        }
    }
}

extension LeanParser {
    static func declarationInvalidation(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard !input.isEmpty, outputCapacity >= 0 else { return nil }
        guard let result = runScan(
            DeclarationInvalidationInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0, result.invalidated.count <= outputCapacity else { return nil }
        return result.invalidated.map { Int($0) }
    }
}

package struct LeanDeclarationGraphDraft {
    package let id: String
    package let name: String
    package let identifiers: Set<String>

    package init(id: String, name: String, identifiers: Set<String>) {
        self.id = id
        self.name = name
        self.identifiers = identifiers
    }
}

extension LeanParser {
    static func declarationReferenceEdges(
        declarations: [LeanDeclarationGraphDraft],
        conventionNames: Set<String>
    ) -> [Set<String>]? {

        var tokenValues: [String: UInt64] = [:]
        var tokenStrings: [UInt64: String] = [:]
        func token(for string: String) -> UInt64 {
            if let existing = tokenValues[string] { return existing }
            let value = UInt64(tokenValues.count)
            tokenValues[string] = value
            tokenStrings[value] = string
            return value
        }

        var input: [UInt64] = [UInt64(declarations.count)]
        for declaration in declarations {
            input.append(token(for: declaration.id))
            input.append(token(for: declaration.name))
            let identifiers = declaration.identifiers.sorted().map(token(for:))
            input.append(UInt64(identifiers.count))
            input.append(contentsOf: identifiers)
        }
        let conventions = conventionNames.sorted().map(token(for:))
        input.append(UInt64(conventions.count))
        input.append(contentsOf: conventions)

        let outputCapacity = declarations.count * declarations.count + declarations.count
        guard let result = runScan(
            DeclarationReferenceEdgesInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0 else { return nil }
        let output = result.output
        let wordCount = output.count

        var offset = 0
        var rows: [Set<String>] = []
        rows.reserveCapacity(declarations.count)
        for _ in declarations {
            guard offset < Int(wordCount) else { return nil }
            let referenceCount = Int(output[offset])
            offset += 1
            guard referenceCount <= declarations.count, offset + referenceCount <= Int(wordCount) else { return nil }
            var references = Set<String>()
            for _ in 0..<referenceCount {
                guard let id = tokenStrings[output[offset]] else { return nil }
                references.insert(id)
                offset += 1
            }
            rows.append(references)
        }
        guard offset == Int(wordCount) else { return nil }
        return rows
    }
}

package func buildDeclarationReferenceEdgesWithLean(
    declarations: [LeanDeclarationGraphDraft],
    conventionNames: Set<String>
) -> [Set<String>]? {
    LeanParser.declarationReferenceEdges(declarations: declarations, conventionNames: conventionNames)
}

enum JsExportDeclarationKind: UInt8 {
    case other = 0
    case function = 1
    case property = 2
    case classLike = 3
    case constructor = 4
}

enum JsExportDeclarationSite {
    case declaration(isTopLevel: Bool, fileExported: Bool, explicitlyExported: Bool)
    case member(visibility: Visibility)
}

enum JsExportDeclarationCheck: UInt8 {
    case none = 0
    case function = 1
    case property = 2
    case members = 3
    case constructorParameters = 4
}

enum JsExportFunctionCheck: UInt8 {
    case suspendDiagnostic = 1
    case parameters = 2
    case returnType = 3
}

extension LeanParser {
    static func jsExportDeclarationCheck(
        kind: JsExportDeclarationKind,
        site: JsExportDeclarationSite
    ) -> JsExportDeclarationCheck? {
        let input: JsExportDeclarationPlanInput
        switch site {
        case let .declaration(isTopLevel, fileExported, explicitlyExported):
            input = JsExportDeclarationPlanInput(
                kind: kind.rawValue,
                isMember: 0,
                visibility: 0,
                isTopLevel: isTopLevel ? 1 : 0,
                fileExported: fileExported ? 1 : 0,
                explicitlyExported: explicitlyExported ? 1 : 0
            )
        case let .member(visibility):
            let visibilityCode: UInt8 = switch visibility {
            case .private: 0
            case .internal: 1
            case .protected: 2
            case .public: 3
            }
            input = JsExportDeclarationPlanInput(
                kind: kind.rawValue, isMember: 1, visibility: visibilityCode,
                isTopLevel: 0, fileExported: 0, explicitlyExported: 0
            )
        }
        guard let result = bindings?.scalars.jsExportDeclarationPlan.call(input) else { return nil }
        return JsExportDeclarationCheck(rawValue: result.check)
    }

    static func jsExportFunctionChecks(isSuspend: Bool) -> [JsExportFunctionCheck]? {
        guard let result = bindings?.scalars.jsExportFunctionChecks.call(
            JsExportFunctionChecksInput(isSuspend: isSuspend ? 1 : 0)
        ) else { return nil }
        var checks: [JsExportFunctionCheck] = []
        for code in [result.first, result.second, result.third] where code != 0 {
            guard let check = JsExportFunctionCheck(rawValue: code) else { return nil }
            checks.append(check)
        }
        return checks
    }
}
