import Foundation

// MARK: - DeclarationSupport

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

typealias JsExportDeclarationKind = LeanBindings.JsExportDeclarationPlan.Kind

enum JsExportDeclarationSite {
    case declaration(isTopLevel: Bool, fileExported: Bool, explicitlyExported: Bool)
    case member(visibility: Visibility)
}

enum JsExportDeclarationCheck: Equatable {
    case none
    case function
    case property
    case members
    case constructorParameters
}

typealias JsExportFunctionCheck = LeanBindings.JsExportDeclarationPlan.FunctionCheck

extension LeanParser {
    static func jsExportDeclarationCheck(
        kind: JsExportDeclarationKind,
        site: JsExportDeclarationSite
    ) -> JsExportDeclarationCheck? {
        let input: JsExportDeclarationPlanInput
        switch site {
        case let .declaration(isTopLevel, fileExported, explicitlyExported):
            input = JsExportDeclarationPlanInput(
                kind: kind,
                isMember: false,
                visibility: .privateMember,
                isTopLevel: isTopLevel,
                fileExported: fileExported,
                explicitlyExported: explicitlyExported
            )
        case let .member(visibility):
            let leanVisibility: LeanBindings.OverrideVisibility.Visibility = switch visibility {
            case .public: .publicMember
            case .internal: .internalMember
            case .protected: .protectedMember
            case .private: .privateMember
            }
            input = JsExportDeclarationPlanInput(
                kind: kind, isMember: true, visibility: leanVisibility,
                isTopLevel: false, fileExported: false, explicitlyExported: false
            )
        }
        guard let result = bindings?.scalars.jsExportDeclarationPlan.call(input) else { return nil }
        return switch result.check {
        case nil: JsExportDeclarationCheck.none
        case .function: .function
        case .property: .property
        case .members: .members
        case .constructorParameters: .constructorParameters
        }
    }

    static func jsExportFunctionChecks(isSuspend: Bool) -> [JsExportFunctionCheck]? {
        guard let result = bindings?.scalars.jsExportFunctionChecks.call(
            JsExportFunctionChecksInput(isSuspend: isSuspend)
        ) else { return nil }
        return [result.first, result.second, result.third].compactMap { $0 }
    }
}

// MARK: - DeclarationInheritanceSupport

extension LeanParser {
    private typealias CapturedUpperBoundEntry = @convention(c) (UnsafePointer<UInt8>?, Int, UInt8) -> UInt8

    private static let capturedUpperBoundEntry = featureSymbol(
        "kswiftk_lean_parser_captured_upper_bound",
        as: CapturedUpperBoundEntry.self
    )

    static func capturedUpperBoundApproximation(_ input: [UInt8], position: UInt8) -> Bool? {
        guard let call = capturedUpperBoundEntry else { return nil }
        return input.withUnsafeBufferPointer { buffer in
            switch call(buffer.baseAddress, buffer.count, position) {
            case 0: false
            case 1: true
            default: nil
            }
        }
    }
}

extension LeanParser {
    private typealias DiagnoseMissingActual = @convention(c) (UInt8, UInt8, UInt8) -> UInt64

    private static let expectOrderEntry = featureSymbol(
        "kswiftk_lean_batch_expect_actual_order", as: LeanBatchCall.EntryPoint.self
    )
    private static let actualCandidatesEntry = featureSymbol(
        "kswiftk_lean_batch_expect_actual_candidates", as: LeanBatchCall.EntryPoint.self
    )
    private static let missingActualEntry = featureSymbol(
        "kswiftk_lean_parser_expect_actual_missing", as: DiagnoseMissingActual.self
    )

    static func orderExpectDeclarations(
        _ expects: [(symbol: SemanticSymbol, nestingDepth: Int)]
    ) -> [SemanticSymbol]? {
        guard !expects.isEmpty else { return [] }
        var input: [UInt64] = []
        input.reserveCapacity(expects.count * 2)
        for (symbol, depth) in expects {
            input.append(UInt64(depth))
            input.append(expectActualOrderKey(symbol.id))
        }
        guard case let .success(indices) = LeanBatchCall.invoke(
            expectOrderEntry, input: input, outputCapacity: expects.count
        ), indices.count == expects.count,
            indices.allSatisfy({ $0 < expects.count })
        else { return nil }
        return indices.map { expects[Int($0)].symbol }
    }

    static func planActualCandidates(
        expect: SemanticSymbol,
        direct: [SemanticSymbol],
        aliasMembers: [SemanticSymbol]
    ) -> (candidates: [SemanticSymbol], hasDirectActual: Bool)? {
        let candidates = direct + aliasMembers
        guard !candidates.isEmpty else { return ([], false) }
        let expectFlags = flag(expect.kind == .class, bit: 0)
            | flag(expect.kind == .annotationClass, bit: 1)
            | flag(expect.flags.contains(.importedLibrary), bit: 2)
        var input: [UInt64] = [expectFlags, UInt64(direct.count)]
        input.reserveCapacity(2 + candidates.count * 2)
        for candidate in candidates {
            input.append(expectActualOrderKey(candidate.id))
            input.append(
                flag(candidate.kind == expect.kind, bit: 0)
                    | flag(candidate.kind == .typeAlias, bit: 1)
                    | flag(candidate.flags.contains(.actualDeclaration), bit: 2)
                    | flag(candidate.flags.contains(.importedLibrary), bit: 3)
            )
        }

        guard case let .success(output) = LeanBatchCall.invoke(
            actualCandidatesEntry, input: input, outputCapacity: candidates.count + 1
        ), let hasDirectActual = output.first, hasDirectActual <= 1
        else { return nil }
        let indices = output.dropFirst()
        guard indices.allSatisfy({ $0 < candidates.count }) else { return nil }
        return (indices.map { candidates[Int($0)] }, hasDirectActual == 1)
    }

    static func shouldDiagnoseMissingActual(
        commonModule: Bool, hasDirectActual: Bool, optionalExpectation: Bool
    ) -> Bool? {
        guard let result = missingActualEntry?(
            commonModule ? 1 : 0, hasDirectActual ? 1 : 0, optionalExpectation ? 1 : 0
        ), result <= 1 else { return nil }
        return result == 1
    }

    private static func expectActualOrderKey(_ id: SymbolID) -> UInt64 {
        UInt64(Int64(id.rawValue) - Int64(Int32.min))
    }

    private static func flag(_ value: Bool, bit: Int) -> UInt64 {
        value ? 1 << bit : 0
    }
}

/// Typed bridge for the per-tier step of the inherited nested classifier
/// walk. The transport layout is documented in
/// `Sources/LeanParser/ParserProofs/Runtime/InheritedNestedClassifiers.lean`;
/// the kind and visibility codes mirror the constants in
/// `ParserProofs/InheritedNestedClassifiers.lean`.
///
/// Symbols travel as sign-extended raw values so every legal `SymbolID` —
/// including the negative raw values of synthetic symbols — round-trips
/// bit-exactly through the word transport.
struct InheritedNestedClassifierCandidateFacts: Equatable {
    let symbol: UInt64
    let kind: UInt64
    let parent: UInt64?
    let isExpect: Bool
    let hasActual: Bool
    let visibility: UInt64
    let externallyAccessible: Bool
}

struct InheritedNestedClassifierOwnerFacts {
    let symbol: UInt64
    let supers: [(symbol: UInt64, kind: UInt64)]
    let candidates: [InheritedNestedClassifierCandidateFacts]
}

struct InheritedNestedClassifierTierOutcome: Equatable {
    let found: [UInt64]
    let nextOwners: [UInt64]
    let visited: [UInt64]
}

extension LeanParser {
    /// Runs one tier of the walk. A bridge failure here is never a input-dependent
    /// condition — the output is bounded by the input word count and the host
    /// encodes the input itself — so it is a hard invariant violation, exactly
    /// like the other fully migrated production bridges.
    static func inheritedNestedClassifierTier(
        visited: [UInt64],
        owners: [InheritedNestedClassifierOwnerFacts]
    ) -> InheritedNestedClassifierTierOutcome {
        var tokens: [UInt64] = [UInt64(visited.count)]
        tokens.append(contentsOf: visited)
        tokens.append(UInt64(owners.count))
        for owner in owners {
            tokens.append(owner.symbol)
            tokens.append(UInt64(owner.supers.count))
            for supertype in owner.supers {
                tokens.append(supertype.symbol)
                tokens.append(supertype.kind)
            }
            tokens.append(UInt64(owner.candidates.count))
            for candidate in owner.candidates {
                tokens.append(candidate.symbol)
                tokens.append(candidate.kind)
                tokens.append(candidate.parent == nil ? 0 : 1)
                tokens.append(candidate.parent ?? 0)
                tokens.append(candidate.isExpect ? 1 : 0)
                tokens.append(candidate.hasActual ? 1 : 0)
                tokens.append(candidate.visibility)
                tokens.append(candidate.externallyAccessible ? 1 : 0)
            }
        }
        guard let result = runScan(InheritedNestedClassifiersInput(tokens: tokens)) else {
            preconditionFailure("Lean inherited nested classifier tier scan is unavailable")
        }
        guard result.valid == 1 else {
            preconditionFailure("Lean inherited nested classifier tier scan rejected the encoded input")
        }
        guard let outcome = decodeInheritedNestedClassifierTier(result.words) else {
            preconditionFailure("Lean inherited nested classifier tier scan returned a malformed outcome")
        }
        return outcome
    }

    private static func decodeInheritedNestedClassifierTier(_ words: [UInt64]) -> InheritedNestedClassifierTierOutcome? {
        func section(_ start: Int) -> (values: [UInt64], next: Int)? {
            guard start < words.count else { return nil }
            let count = Int(words[start])
            guard count >= 0, start + 1 + count <= words.count else { return nil }
            return (Array(words[(start + 1) ..< (start + 1 + count)]), start + 1 + count)
        }
        guard let found = section(0),
              let nextOwners = section(found.next),
              let visited = section(nextOwners.next),
              visited.next == words.count
        else {
            return nil
        }
        return InheritedNestedClassifierTierOutcome(
            found: found.values,
            nextOwners: nextOwners.values,
            visited: visited.values
        )
    }
}

extension LeanParser {
    private typealias ReadPropertyFact = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> UInt64
    private typealias LoadPropertyIDs = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> Int
    private typealias ReadPropertyID = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias ResolvePropertyVisibility = @convention(c) (
        UnsafeMutableRawPointer, ReadPropertyFact, LoadPropertyIDs, ReadPropertyID, UInt32
    ) -> UInt64

    private static let resolvePropertyVisibility = featureSymbol(
        "kswiftk_lean_parser_inherited_property_visibility", as: ResolvePropertyVisibility.self
    )

    private enum PropertyFact: UInt8 {
        case member
        case owner
        case sourceProperty
    }

    private final class PropertyVisibilityLookup {
        let symbols: SymbolTable
        let sourceProperty: (SymbolID) -> PropertyDecl?
        var ids: [SymbolID] = []

        init(symbols: SymbolTable, sourceProperty: @escaping (SymbolID) -> PropertyDecl?) {
            self.symbols = symbols
            self.sourceProperty = sourceProperty
        }

        func read(_ fact: PropertyFact, for id: SymbolID) -> UInt64 {
            switch fact {
            case .member:
                guard let symbol = symbols.symbol(id) else { return 0 }
                guard symbol.kind == .property else { return 1 }
                return UInt64(UInt32(bitPattern: symbol.name.rawValue)) << 32
                    | UInt64(symbol.visibility.transportOrdinal + 2)
            case .owner:
                return symbols.parentSymbol(for: id).map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max
            case .sourceProperty:
                guard let property = sourceProperty(id) else { return .max }
                return UInt64(UInt32(bitPattern: property.name.rawValue)) << 32
                    | UInt64(UInt32(bitPattern: property.modifiers.rawValue))
            }
        }
    }

    static func inheritedPropertyVisibility(
        of property: SymbolID,
        symbols: SymbolTable,
        sourceProperty: @escaping (SymbolID) -> PropertyDecl?
    ) -> Visibility? {
        let resolve = requireLeanResult(resolvePropertyVisibility)
        let lookup = PropertyVisibilityLookup(symbols: symbols, sourceProperty: sourceProperty)
        let code = withExtendedLifetime(lookup) {
            resolve(
                Unmanaged.passUnretained(lookup).toOpaque(),
                { context, node, field in
                    let lookup = Unmanaged<PropertyVisibilityLookup>.fromOpaque(context).takeUnretainedValue()
                    return lookup.read(PropertyFact(rawValue: field)!, for: SymbolID(rawValue: Int32(bitPattern: node)))
                },
                { context, node, children in
                    let lookup = Unmanaged<PropertyVisibilityLookup>.fromOpaque(context).takeUnretainedValue()
                    let id = SymbolID(rawValue: Int32(bitPattern: node))
                    lookup.ids = children == 0
                        ? lookup.symbols.directSupertypes(for: id)
                        : lookup.symbols.declaredChildren(of: id)
                    return lookup.ids.count
                },
                { context, index in
                    let lookup = Unmanaged<PropertyVisibilityLookup>.fromOpaque(context).takeUnretainedValue()
                    return UInt32(bitPattern: lookup.ids[index].rawValue)
                },
                UInt32(bitPattern: property.rawValue)
            )
        }
        guard code != 0 else { return nil }
        return requireLeanResult(Int(exactly: code).flatMap { Visibility(rawValue: $0 - 1) })
    }
}

extension LeanParser {
    /// Decodes Lean `@IntroducedAt` overload plans. The input uses three bytes
    /// per value parameter: flags bit 0 = versioned, bit 1 = has default,
    /// bit 2 = vararg, followed by the little-endian sorted version rank + 1.
    /// Remaining input bytes are ignored padding that reserves enough scan
    /// output capacity for the quadratic wrapper-index stream.
    static func introducedAtOverloadPlans(
        parameters: [(versionRank: Int?, hasDefault: Bool, isVararg: Bool)],
        versionCount: Int,
        hasJvmOverloads: Bool
    ) -> [(indices: [Int], preservesDefaultValues: Bool)]? {
        let parameterCount = parameters.count
        guard versionCount >= 0, versionCount <= UInt16.max - 1 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(parameterCount * 3)
        for parameter in parameters {
            var flags: UInt8 = 0
            if parameter.versionRank != nil { flags |= 1 }
            if parameter.hasDefault { flags |= 2 }
            if parameter.isVararg { flags |= 4 }
            let versionCode = parameter.versionRank.map { $0 + 1 } ?? 0
            guard versionCode >= 0, versionCode <= UInt16.max else { return nil }
            bytes.append(flags)
            bytes.append(UInt8(versionCode & 0xff))
            bytes.append(UInt8((versionCode >> 8) & 0xff))
        }

        let paddedCount = max(bytes.count, 16 * parameterCount * (parameterCount + 2))
        if paddedCount > bytes.count {
            bytes.append(contentsOf: repeatElement(0, count: paddedCount - bytes.count))
        }

        guard let result = runScan(IntroducedAtPlansInput(
            bytes: bytes,
            parameterCount: UInt64(parameterCount),
            versionCount: UInt64(versionCount),
            hasJvmOverloads: hasJvmOverloads ? 1 : 0
        )), let planCountWord = result.words.first,
              planCountWord <= UInt64(Int.max)
        else { return nil }

        let planCount = Int(planCountWord)
        var offset = 1
        var plans: [(indices: [Int], preservesDefaultValues: Bool)] = []
        plans.reserveCapacity(planCount)
        for _ in 0 ..< planCount {
            guard offset + 2 <= result.words.count,
                  result.words[offset] <= 1,
                  result.words[offset + 1] <= UInt64(Int.max)
            else { return nil }
            let preservesDefaults = result.words[offset] == 1
            let indexCount = Int(result.words[offset + 1])
            offset += 2
            guard offset + indexCount <= result.words.count else { return nil }

            var indices: [Int] = []
            indices.reserveCapacity(indexCount)
            for _ in 0 ..< indexCount {
                let word = result.words[offset]
                guard word <= UInt64(Int.max) else { return nil }
                let index = Int(word)
                guard index >= 0, index < parameterCount else { return nil }
                indices.append(index)
                offset += 1
            }
            guard indices == indices.sorted(), indices.count == Set(indices).count else { return nil }
            plans.append((indices: indices, preservesDefaultValues: preservesDefaults))
        }
        guard offset == result.words.count else { return nil }
        return plans
    }
}

extension LeanParser {
    /// Compares two ASCII `@IntroducedAt` version strings through Lean.
    /// Result encoding is 0 = less, 1 = equal, 2 = greater. Non-ASCII input
    /// returns nil so callers keep the Unicode-aware compatibility path.
    static func introducedAtVersionOrdering(_ left: String, _ right: String) -> Int? {
        guard left.allSatisfy(\.isASCII), right.allSatisfy(\.isASCII) else { return nil }
        let leftBytes = Array(left.utf8)
        let rightBytes = Array(right.utf8)
        guard let result = runScan(IntroducedAtVersionInput(
            bytes: leftBytes + rightBytes,
            leftLength: UInt64(leftBytes.count)
        )), result.words.count == 1 else { return nil }
        switch result.words[0] {
        case 0: return -1
        case 1: return 0
        case 2: return 1
        default: return nil
        }
    }
}

extension LeanParser {
    enum LateinitQuery: UInt8 {
        case valueIsKProperty0 = 0
        case isUnbound = 1
        case propertyFlags = 2
        case owner = 3
        case declaringFile = 4
        case parent = 5
    }

    enum LateinitIsInitializedDecision: Int32 {
        case deferToMemberLookup = 0
        case accept = 1
        case requiresPropertyLiteral = 2
        case requiresLateinitProperty = 3
        case inaccessibleBackingField = 4
    }

    private typealias LateinitQueryBody = (LateinitQuery, UInt64) -> UInt64
    private typealias ReadLateinitFact = @convention(c) (UnsafeRawPointer, UInt8, UInt64) -> UInt64
    private typealias ComputeLateinitDecision = @convention(c) (
        UnsafeRawPointer, UInt8, UInt64, UInt64, Int, ReadLateinitFact
    ) -> Int32

    private static let lateinitDecisionEntry = featureSymbol(
        "kswiftk_lean_parser_lateinit_is_initialized", as: ComputeLateinitDecision.self
    )

    static let absentLateinitID = UInt64.max
    static let lateinitPackageOwner = UInt64.max - 1

    static func lateinitID(_ value: Int32?) -> UInt64 {
        value.map { UInt64(UInt32(bitPattern: $0)) } ?? absentLateinitID
    }

    static func lateinitIsInitializedDecision(
        literal: Bool, file: FileID, enclosingClass: SymbolID?, symbolCount: Int,
        query: (LateinitQuery, UInt64) -> UInt64
    ) -> LateinitIsInitializedDecision {
        let compute = requireLeanResult(lateinitDecisionEntry)
        return withoutActuallyEscaping(query) { query in
            withUnsafePointer(to: query) { context in
                let raw = compute(
                    UnsafeRawPointer(context), literal ? 1 : 0, lateinitID(file.rawValue),
                    lateinitID(enclosingClass?.rawValue), symbolCount,
                    { context, kind, id in
                        let read = context.assumingMemoryBound(to: LateinitQueryBody.self).pointee
                        return read(requireLeanResult(LateinitQuery(rawValue: kind)), id)
                    }
                )
                return requireLeanResult(LateinitIsInitializedDecision(rawValue: raw))
            }
        }
    }
}

extension LeanParser {
    private typealias LoadOverrideMembers = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> Int
    private typealias ReadOverrideMember = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias EmitOverrideCandidate = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias CollectOverrideCandidates = @convention(c) (
        UInt32, UnsafeMutableRawPointer, LoadOverrideMembers, ReadOverrideMember, EmitOverrideCandidate
    ) -> Int32

    private static let nearestOverrideCandidatesEntry = featureSymbol(
        "kswiftk_lean_parser_nearest_override_candidates", as: CollectOverrideCandidates.self
    )

    private final class OverrideCandidateLookup {
        let parents: (SymbolID) -> [SymbolID]
        let matches: (SymbolID) -> [SymbolID]
        var members: [SymbolID] = []
        var candidates: [SymbolID] = []

        init(parents: @escaping (SymbolID) -> [SymbolID], matches: @escaping (SymbolID) -> [SymbolID]) {
            self.parents = parents
            self.matches = matches
        }
    }

    static func nearestOverrideCandidates(
        owner: SymbolID,
        parents: @escaping (SymbolID) -> [SymbolID],
        matches: @escaping (SymbolID) -> [SymbolID]
    ) -> [SymbolID]? {
        guard let collect = nearestOverrideCandidatesEntry else { return nil }
        let lookup = OverrideCandidateLookup(parents: parents, matches: matches)
        let success = withExtendedLifetime(lookup) {
            collect(
                UInt32(bitPattern: owner.rawValue), Unmanaged.passUnretained(lookup).toOpaque(),
                { context, rawOwner, wantMatches in
                    let lookup = Unmanaged<OverrideCandidateLookup>.fromOpaque(context).takeUnretainedValue()
                    let owner = SymbolID(rawValue: Int32(bitPattern: rawOwner))
                    lookup.members = wantMatches == 0 ? lookup.parents(owner) : lookup.matches(owner)
                    return lookup.members.count
                },
                { context, index in
                    let lookup = Unmanaged<OverrideCandidateLookup>.fromOpaque(context).takeUnretainedValue()
                    return UInt32(bitPattern: lookup.members[index].rawValue)
                },
                { context, rawCandidate in
                    let lookup = Unmanaged<OverrideCandidateLookup>.fromOpaque(context).takeUnretainedValue()
                    lookup.candidates.append(SymbolID(rawValue: Int32(bitPattern: rawCandidate)))
                }
            )
        }
        return success == 1 ? lookup.candidates : nil
    }
}

extension LeanParser {
    private static let nominalLayoutOrderEntry = featureSymbol("kswiftk_lean_parser_nominal_layout_order", as: ComputeNominalLayoutOrder.self)

    private typealias LoadNominalParents = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Int
    private typealias ReadNominalParent = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias EmitNominalLayout = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> Void
    private typealias ComputeNominalLayoutOrder = @convention(c) (
        UnsafePointer<UInt32>, Int, UInt64, UInt64, UnsafeMutableRawPointer,
        LoadNominalParents, ReadNominalParent, EmitNominalLayout
    ) -> Int32

    enum NominalLayoutIssue: UInt8 {
        case cycle = 1
        case depth = 2
        case count = 3
    }

    private final class NominalLayoutIO {
        let parents: (SymbolID) -> [SymbolID]
        let report: (NominalLayoutIssue, SymbolID) -> Void
        var currentParents: [SymbolID] = []
        var order: [SymbolID] = []

        init(
            parents: @escaping (SymbolID) -> [SymbolID],
            report: @escaping (NominalLayoutIssue, SymbolID) -> Void
        ) {
            self.parents = parents
            self.report = report
        }
    }

    static func nominalLayoutOrder(
        roots: [SymbolID], maxDepth: Int, maxTypes: Int,
        parents: @escaping (SymbolID) -> [SymbolID],
        report: @escaping (NominalLayoutIssue, SymbolID) -> Void
    ) -> [SymbolID]? {
        guard !roots.isEmpty else { return [] }
        guard let nominalLayoutOrder = nominalLayoutOrderEntry else { return nil }
        let io = NominalLayoutIO(parents: parents, report: report)
        let rootIDs = roots.map { UInt32(bitPattern: $0.rawValue) }
        let success = withExtendedLifetime(io) {
            rootIDs.withUnsafeBufferPointer { rootBuffer in
                nominalLayoutOrder(
                    rootBuffer.baseAddress!, rootBuffer.count, UInt64(clamping: maxDepth),
                    UInt64(clamping: maxTypes), Unmanaged.passUnretained(io).toOpaque(),
                    { context, node in
                        let io = Unmanaged<NominalLayoutIO>.fromOpaque(context).takeUnretainedValue()
                        io.currentParents = io.parents(SymbolID(rawValue: Int32(bitPattern: node)))
                        return io.currentParents.count
                    },
                    { context, index in
                        let io = Unmanaged<NominalLayoutIO>.fromOpaque(context).takeUnretainedValue()
                        return UInt32(bitPattern: io.currentParents[index].rawValue)
                    },
                    { context, code, node in
                        let io = Unmanaged<NominalLayoutIO>.fromOpaque(context).takeUnretainedValue()
                        let symbol = SymbolID(rawValue: Int32(bitPattern: node))
                        if let issue = NominalLayoutIssue(rawValue: code) {
                            io.report(issue, symbol)
                        } else {
                            io.order.append(symbol)
                        }
                    }
                )
            }
        }
        return success == 1 ? io.order : nil
    }
}

extension LeanParser {
    enum CompletionShape: UInt8 {
        case leaf = 0
        case returnExpr = 1
        case primary = 2
        case pair = 3
        case ifExpr = 4
        case whenExpr = 5
        case tryExpr = 6
        case block = 7
        case indexed = 8
        case call = 9
    }

    enum CompletionQuery: UInt8 {
        case isNothing = 0
        case returnsThroughLambda = 1
        case hasLambdaReturnTarget = 2
        case primary = 3
        case secondary = 4
        case tail = 5
        case alternative = 6
        case isExhaustive = 7
        case finallyBody = 8
        case directBlockReturn = 9
        case containsBlockReturn = 10
        case guardedReceiver = 11
        case hasInlineSignature = 12
        case inlineBodyCompletes = 13
    }

    private typealias CompletionOracle = (CompletionQuery, Int) -> Bool
    private typealias CompletionCallback = @convention(c) (UnsafeRawPointer, UInt8, Int) -> UInt8
    private typealias CompletionEntry = @convention(c) (
        UnsafeRawPointer, CompletionCallback, UInt8, UInt8, Int
    ) -> UInt64

    private static let completionEntry = featureSymbol(
        "kswiftk_lean_parser_normal_completion", as: CompletionEntry.self
    )

    static func normalCompletion(
        _ shape: CompletionShape, inlined: Bool = false, count: Int = 0,
        ask: (CompletionQuery, Int) -> Bool
    ) -> Bool {
        guard let completionEntry else {
            preconditionFailure("Lean normal completion is unavailable")
        }
        // The bridge calls the oracle synchronously and never retains its address.
        let result = withoutActuallyEscaping(ask) { oracle in
            withUnsafePointer(to: oracle) { pointer in
                completionEntry(pointer, { context, tag, index in
                    guard let query = CompletionQuery(rawValue: tag) else {
                        preconditionFailure("Unknown normal completion query")
                    }
                    let ask = context.assumingMemoryBound(to: CompletionOracle.self).pointee
                    return ask(query, index) ? 1 : 0
                }, shape.rawValue, inlined ? 1 : 0, count)
            }
        }
        switch result {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Invalid Lean normal completion result")
        }
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding. A
    /// missing symbol disables only this planner and leaves the Swift
    /// compatibility decision in place.
    private static let reifiedPatchPlanScalarBinding: ReifiedPatchPlanScalar? = {
        ReifiedPatchPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func reifiedPatchPlanAction(_ input: ReifiedPatchPlanInput) -> LeanBindings.ReifiedPatchPlan.PatchAction? {
        reifiedPatchPlanScalarBinding?.call(input)?.action
    }
}

extension LeanParser {
    static func suspensionContextLambdaFlags(suppliesSuspension: Bool, inheritsInline: Bool) -> UInt64 {
        var flags: UInt64 = 0
        if suppliesSuspension { flags |= 1 }
        if inheritsInline { flags |= 2 }
        return flags
    }

    static func suspensionContextAllowsSuspension(functionIsSuspend: Bool, lambdaFlags: [UInt64]) -> Bool? {
        guard let result = runScan(SuspensionContextsInput(values: lambdaFlags, functionIsSuspend: functionIsSuspend)),
              result.valid
        else { return nil }
        return result.allowed
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let symbolRecognitionScalarBinding: SymbolRecognitionScalar? = {
        SymbolRecognitionScalar(resolve: resolveFeatureSymbol)
    }()

    /// Keeps the legacy call shape used by the lexer: the packed result is
    /// `consumed * 256 + symbolCode + 1`, zero when nothing matches.
    static func recognizeSymbol(
        _ first: UInt8, _ second: UInt8, _ third: UInt8, _ fourth: UInt8, _ fifth: UInt8,
        count: UInt8
    ) -> UInt64? {
        guard let result = symbolRecognitionScalarBinding?.call(
            SymbolRecognitionInput(first: first, second: second, third: third, fourth: fourth, fifth: fifth, count: count)
        ) else { return nil }
        guard result.matched != 0 else { return 0 }
        return UInt64(result.consumed) * 256 + UInt64(result.symbolCode) + 1
    }
}

extension LeanParser {
    static func tailResultConversionRoute(
        bytes: [UInt8],
        isVirtual: Bool,
        hasSymbol: Bool,
        isSuspendCall: Bool,
        hasDerivedArgument: Bool,
        hasResult: Bool
    ) -> UInt8? {
        runScan(TailResultConversionInput(
            bytes: bytes,
            isVirtual: isVirtual,
            hasSymbol: hasSymbol,
            isSuspendCall: isSuspendCall,
            hasDerivedArgument: hasDerivedArgument,
            hasResult: hasResult
        ))?.route
    }
}

// MARK: - AbstractMemberDelegationTraversal

struct LeanDelegatedMemberTraversalPlan {
    let pairs: [(declaringClass: SymbolID, interface: SymbolID)]
    let delegatedNominals: Set<SymbolID>
}

enum LeanAbstractMemberDelegationTraversal {
    private struct NodeRow {
        let id: UInt64
        let kind: UInt64
        let supertypes: [UInt64]
        let delegatedInterfaces: [UInt64]
    }

    static func plan(
        for classSymbol: SymbolID,
        directDelegatedInterfaces: [SymbolID],
        reachableNominals: Set<SymbolID>,
        symbols: SymbolTable
    ) -> LeanDelegatedMemberTraversalPlan? {
        let nominalIDs = reachableNominals.sorted { $0.rawValue < $1.rawValue }

        var rows: [NodeRow] = []
        rows.reserveCapacity(nominalIDs.count)
        for id in nominalIDs {
            guard let symbol = symbols.symbol(id),
                  let rawID = encode(id)
            else { continue }

            let kind: UInt64
            let delegatedInterfaces: [SymbolID]
            switch symbol.kind {
            case .class, .object, .enumClass, .annotationClass:
                kind = 1
                delegatedInterfaces = id == classSymbol
                    ? directDelegatedInterfaces : symbols.delegatedInterfaces(forClass: id)
            case .interface:
                kind = 2
                delegatedInterfaces = []
            default:
                continue
            }
            let supertypes = symbols.directSupertypes(for: id).map(encodeRaw)
            rows.append(NodeRow(
                id: rawID,
                kind: kind,
                supertypes: supertypes,
                delegatedInterfaces: delegatedInterfaces.map(encodeRaw)
            ))
        }

        var values: [UInt64] = [UInt64(rows.count)]
        for row in rows {
            values.append(row.id)
            values.append(row.kind)
            values.append(UInt64(row.supertypes.count))
            values.append(contentsOf: row.supertypes)
            values.append(UInt64(row.delegatedInterfaces.count))
            values.append(contentsOf: row.delegatedInterfaces)
        }
        guard let symbolCount = UInt64(exactly: symbols.count) else { return nil }
        return plan(
            rootClass: classSymbol,
            symbolCount: symbolCount,
            encodedNodes: values
        )
    }

    static func plan(
        rootClass: SymbolID,
        symbolCount: UInt64,
        encodedNodes: [UInt64]
    ) -> LeanDelegatedMemberTraversalPlan? {
        guard let root = encode(rootClass), encodedNodes.count <= Int.max / 2 else { return nil }
        let capacityBoost = encodedNodes.count * 2
        guard let result = LeanParser.runScan(
            AbstractMemberDelegationTraversalScanInput(
                values: encodedNodes,
                rootClass: root,
                symbolCount: symbolCount
            ),
            capacityBoost: capacityBoost
        ), result.valid != 0,
           let pairCount = Int(exactly: result.pairCount),
           pairCount <= result.values.count / 2
        else { return nil }

        let pairWordCount = pairCount * 2
        var pairs: [(declaringClass: SymbolID, interface: SymbolID)] = []
        pairs.reserveCapacity(pairCount)
        for index in 0 ..< pairCount {
            guard let declaringClass = decode(result.values[index * 2]),
                  let interface = decode(result.values[index * 2 + 1])
            else { return nil }
            pairs.append((declaringClass, interface))
        }
        var delegatedNominals: Set<SymbolID> = []
        for rawID in result.values.dropFirst(pairWordCount) {
            guard let id = decode(rawID) else { return nil }
            delegatedNominals.insert(id)
        }
        return LeanDelegatedMemberTraversalPlan(pairs: pairs, delegatedNominals: delegatedNominals)
    }

    private static func encode(_ id: SymbolID) -> UInt64? {
        guard id.rawValue >= 0 else { return nil }
        return UInt64(exactly: id.rawValue)
    }

    private static func encodeRaw(_ id: SymbolID) -> UInt64 {
        UInt64(bitPattern: Int64(id.rawValue))
    }

    private static func decode(_ rawID: UInt64) -> SymbolID? {
        let value = Int32(truncatingIfNeeded: rawID)
        guard UInt64(bitPattern: Int64(value)) == rawID else { return nil }
        return SymbolID(rawValue: value)
    }
}

// MARK: - InheritedInterfaceAccessors

extension LeanParser {
    static func inheritedInterfaceAccessorStep(
        accessors: (getter: Bool, setter: Bool),
        supportsSetter: Bool,
        candidateIsMutable: Bool,
        getterMatches: Bool,
        setterMatches: Bool
    ) -> (accessors: (getter: Bool, setter: Bool), isComplete: Bool) {
        let result = requireLeanResult(bindings?.scalars.inheritedInterfaceAccessors.call(
            InheritedInterfaceAccessorsInput(
                needsGetter: accessors.getter,
                needsSetter: accessors.setter,
                supportsSetter: supportsSetter,
                candidateIsMutable: candidateIsMutable,
                getterMatches: getterMatches,
                setterMatches: setterMatches
            )
        ))
        return ((result.needsGetter, result.needsSetter), result.isComplete)
    }
}

// MARK: - DiamondOverride

enum LeanDiamondOverride {
    struct InterfaceProvider {
        let implementationID: SymbolID
        let directInterfaceID: SymbolID
        let ownerInterfaceID: SymbolID
        let inheritanceDepth: Int
        let isConcrete: Bool
        let isOverride: Bool
    }

    struct Bucket {
        let superclassMembers: [SymbolID]
        let coveredInterfaces: Set<SymbolID>
        let providers: [InterfaceProvider]
    }

    struct Conflict: Equatable {
        enum Kind: UInt64 {
            case superclass = 1
            case interfaces = 2
        }

        let kind: Kind
        let providerIDs: [SymbolID]
    }

    private static let entryPoint = LeanParser.featureSymbol(
        "kswiftk_lean_batch_diamond_override", as: LeanBatchCall.EntryPoint.self
    )

    static func decide(
        buckets: [Bucket], inheritedInterfaces: [SymbolID: Set<SymbolID>]
    ) -> [Conflict?] {
        guard !buckets.isEmpty else { return [] }
        var input = [UInt64(buckets.count), UInt64(inheritedInterfaces.count)]

        func appendIDs(_ ids: some Collection<SymbolID>) {
            input.append(UInt64(ids.count))
            input.append(contentsOf: ids.map(encode))
        }

        for (owner, inherited) in inheritedInterfaces {
            input.append(encode(owner))
            appendIDs(inherited)
        }

        var outputCapacity = 0
        for bucket in buckets {
            appendIDs(bucket.superclassMembers)
            appendIDs(bucket.coveredInterfaces)
            input.append(UInt64(bucket.providers.count))
            for provider in bucket.providers {
                input.append(encode(provider.implementationID))
                input.append(encode(provider.directInterfaceID))
                input.append(encode(provider.ownerInterfaceID))
                input.append(UInt64(provider.inheritanceDepth))
                let flags: UInt64 = (provider.isConcrete ? 1 : 0) | (provider.isOverride ? 2 : 0)
                input.append(flags)
            }
            outputCapacity += 2 + bucket.superclassMembers.count + bucket.providers.count
        }

        let output = LeanBatchCall.invoke(entryPoint, input: input, outputCapacity: outputCapacity)
        let words = requireLeanResult(try? output.get())
        return requireLeanResult(decode(words, bucketCount: buckets.count))
    }

    private static func encode(_ id: SymbolID) -> UInt64 {
        // Preserve Int32 ordering when Lean sorts interface IDs as naturals.
        UInt64(UInt32(bitPattern: id.rawValue) ^ 0x8000_0000)
    }

    private static func decode(
        _ output: [UInt64], bucketCount: Int
    ) -> [Conflict?]? {
        var conflicts: [Conflict?] = []
        var index = 0
        for _ in 0 ..< bucketCount {
            guard output.count - index >= 2,
                  let count = Int(exactly: output[index + 1]),
                  count <= output.count - index - 2
            else { return nil }
            let kind = output[index]
            index += 2
            if kind == 0 {
                guard count == 0 else { return nil }
                conflicts.append(nil)
                continue
            }
            guard let conflictKind = Conflict.Kind(rawValue: kind), count > 0 else { return nil }
            var ids: [SymbolID] = []
            ids.reserveCapacity(count)
            for word in output[index ..< index + count] {
                guard let encoded = UInt32(exactly: word) else { return nil }
                ids.append(SymbolID(rawValue: Int32(bitPattern: encoded ^ 0x8000_0000)))
            }
            conflicts.append(Conflict(kind: conflictKind, providerIDs: ids))
            index += count
        }
        return index == output.count ? conflicts : nil
    }
}

// MARK: - ActualTypeAlias

extension LeanParser {
    private typealias AliasLookup = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> UInt64
    private typealias AliasTarget = @convention(c) (UnsafeMutableRawPointer, AliasLookup, UInt32, UInt8) -> UInt64
    private typealias AliasMember = @convention(c) (
        UnsafeMutableRawPointer, AliasLookup, UInt32, UInt8, UInt32, UInt8
    ) -> UInt64

    private static let actualTypeAliasTargetEntry = featureSymbol(
        "kswiftk_lean_parser_actual_typealias_target", as: AliasTarget.self
    )
    private static let actualTypeAliasMemberEntry = featureSymbol(
        "kswiftk_lean_parser_actual_typealias_member", as: AliasMember.self
    )

    private enum AliasLookupField: UInt8 {
        case underlyingType, symbol, actual, parent
    }

    private final class ActualTypeAliasLookup {
        let symbols: SymbolTable
        let types: TypeSystem

        init(symbols: SymbolTable, types: TypeSystem) {
            self.symbols = symbols
            self.types = types
        }

        func read(_ field: AliasLookupField, _ id: SymbolID) -> UInt64 {
            switch field {
            case .underlyingType:
                guard let underlying = symbols.typeAliasUnderlyingType(for: id),
                      case let .classType(type) = types.kind(of: underlying)
                else { return .max }
                let nonNull: UInt64 = type.nullability == .nonNull ? 1 : 0
                return (nonNull << 32) | UInt64(UInt32(bitPattern: type.classSymbol.rawValue))
            case .symbol:
                guard let symbol = symbols.symbol(id) else { return .max }
                let isExpect: UInt64 = symbol.flags.contains(.expectDeclaration) ? 1 : 0
                return (isExpect << 8) | UInt64(LeanParser.symbolKindTransportOrdinal(symbol.kind))
            case .actual:
                return Self.encode(symbols.actualSymbol(for: id))
            case .parent:
                return Self.encode(symbols.parentSymbol(for: id))
            }
        }

        private static func encode(_ id: SymbolID?) -> UInt64 {
            id.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max
        }
    }

    private static let readAliasFact: AliasLookup = { context, field, id in
        let lookup = Unmanaged<ActualTypeAliasLookup>.fromOpaque(context).takeUnretainedValue()
        return lookup.read(AliasLookupField(rawValue: field)!, SymbolID(rawValue: Int32(bitPattern: id)))
    }

    private static func actualTypeAliasTarget(
        from start: SymbolID,
        resolveMemberOwner: Bool,
        context: UnsafeMutableRawPointer
    ) -> SymbolID? {
        let resolve = requireLeanResult(actualTypeAliasTargetEntry)
        let result = resolve(context, readAliasFact, UInt32(bitPattern: start.rawValue), resolveMemberOwner ? 1 : 0)
        precondition(result != UInt64.max, "Lean actual typealias resolution failed")
        return UInt32(exactly: result).map { SymbolID(rawValue: Int32(bitPattern: $0)) }
    }

    static func actualTypeAliasTargetClass(
        for alias: SymbolID, symbols: SymbolTable, types: TypeSystem
    ) -> SymbolID? {
        let lookup = ActualTypeAliasLookup(symbols: symbols, types: types)
        return withExtendedLifetime(lookup) {
            actualTypeAliasTarget(from: alias, resolveMemberOwner: false, context: Unmanaged.passUnretained(lookup).toOpaque())
        }
    }

    static func actualTypeAliasMembers(
        for expectMember: SemanticSymbol, symbols: SymbolTable, types: TypeSystem
    ) -> [SemanticSymbol] {
        guard let expectOwner = symbols.parentSymbol(for: expectMember.id) else { return [] }
        let lookup = ActualTypeAliasLookup(symbols: symbols, types: types)
        return withExtendedLifetime(lookup) {
            let context = Unmanaged.passUnretained(lookup).toOpaque()
            guard let actualOwnerID = actualTypeAliasTarget(from: expectOwner, resolveMemberOwner: true, context: context),
                  let actualOwner = symbols.symbol(actualOwnerID)
            else { return [] }

            let matches = requireLeanResult(actualTypeAliasMemberEntry)
            let owner = UInt32(bitPattern: actualOwnerID.rawValue)
            let expectedKind = symbolKindTransportOrdinal(expectMember.kind)
            let name = actualOwner.fqName + [expectMember.name]
            return symbols.lookupAll(fqName: name).compactMap { symbols.symbol($0) }.filter { member in
                let result = matches(
                    context, readAliasFact, owner, expectedKind,
                    UInt32(bitPattern: member.id.rawValue), symbolKindTransportOrdinal(member.kind)
                )
                precondition(result <= 1, "Lean actual typealias member matching failed")
                return result == 1
            }
        }
    }
}

// MARK: - TypeAliasExpansion

extension LeanParser {
    typealias TypeAliasEntryDecision = LeanBindings.TypeAliasExpansion.EntryDecision

    enum TypeAliasRoute: UInt8 {
        case keep = 0
        case followAlias = 1
        case useActualClass = 2
        case followActualAlias = 3
    }

    private static let typeAliasTargetBinding = TypeAliasTargetScalar(resolve: resolveFeatureSymbol)

    static func typeAliasEntry(
        symbol: SymbolID, visited: [SymbolID], depth: Int, limit: Int
    ) -> TypeAliasEntryDecision {
        let row = TypeAliasEntryInput(
            visited: visited.map { UInt64(UInt32(bitPattern: $0.rawValue)) },
            symbol: UInt64(UInt32(bitPattern: symbol.rawValue)),
            depth: UInt32(clamping: depth),
            limit: UInt32(limit)
        )
        return requireLeanResult(runScan(row)?.decision)
    }

    static func typeAliasTarget(
        isAlias: Bool, isExpect: Bool, actualKind: SymbolKind?, nullable: Bool
    ) -> (route: TypeAliasRoute, makeNullable: Bool) {
        let kind: LeanBindings.TypeAliasExpansion.ActualKind = switch actualKind {
        case .class: .classType
        case .typeAlias: .alias
        default: .absent
        }
        let row = TypeAliasTargetInput(
            isAlias: isAlias,
            isExpect: isExpect,
            actualKind: kind,
            nullable: nullable
        )
        let result = requireLeanResult(typeAliasTargetBinding?.call(row))
        return (requireLeanResult(TypeAliasRoute(rawValue: result.route)), result.makeNullable)
    }
}


// MARK: - TypeAliasConstructorBinding

extension LeanParser {
    enum AliasConstructorBindingSource {
        case owner(Int)
        case specialized(TypeVarID)
    }

    static func typeAliasConstructorBindingPlan(
        ownerArguments: [TypeID?],
        originalSymbols: [SymbolID],
        specializedSymbols: [SymbolID],
        classCount: Int
    ) -> [(destination: Int, source: AliasConstructorBindingSource)] {
        func symbolWord(_ symbol: SymbolID) -> UInt64 {
            UInt64(UInt32(bitPattern: symbol.rawValue))
        }
        var words = ownerArguments.map { $0 == nil ? UInt64(0) : UInt64(1) }
        words.append(contentsOf: originalSymbols.map(symbolWord))
        words.append(contentsOf: specializedSymbols.map(symbolWord))
        let ownerCount = ownerArguments.count
        let input = TypeAliasConstructorBindingInput(
            words: words, classCount: UInt64(classCount),
            ownerCount: UInt64(ownerCount), originalCount: UInt64(originalSymbols.count)
        )
        let result = requireLeanResult(runScan(input, capacityBoost: ownerCount + originalSymbols.count))
        precondition(result.valid && result.routes.count.isMultiple(of: 2), "Invalid Lean alias constructor binding")
        return stride(from: 0, to: result.routes.count, by: 2).map { index in
            let destination = result.routes[index]
            let source = result.routes[index + 1]
            precondition(destination < UInt64(originalSymbols.count), "Invalid Lean alias binding destination")
            if source < UInt64(ownerCount) {
                return (Int(destination), .owner(Int(source)))
            }
            let specializedIndex = source - UInt64(ownerCount)
            precondition(specializedIndex < UInt64(specializedSymbols.count), "Invalid Lean alias binding source")
            return (Int(destination), .specialized(TypeVarID(rawValue: Int32(specializedIndex))))
        }
    }
}

// MARK: - ObjectOwnerPosition

extension LeanParser {
    private static let objectOwnerPositionScalarBinding: ObjectOwnerPositionScalar? = {
        ObjectOwnerPositionScalar(resolve: resolveFeatureSymbol)
    }()

    static func rejectsObjectPosition(ownerKind: UInt8, isLocalOwner: Bool, isCompanion: Bool) -> Bool {
        let input = ObjectOwnerPositionInput(
            ownerKind: ownerKind,
            isLocalOwner: isLocalOwner ? 1 : 0,
            isCompanion: isCompanion ? 1 : 0
        )
        guard let result = objectOwnerPositionScalarBinding?.call(input), result.rejected <= 1 else {
            preconditionFailure("Lean object owner position is unavailable")
        }
        return result.rejected == 1
    }
}

// MARK: - ResolvedSupertypeDiagnostics

struct ResolvedSupertypeDiagnosticPlan: Equatable {
    let candidateIndex: Int
    let diagnosticKind: UInt8
    let rangeStart: Int
    let rangeEnd: Int
}

extension LeanParser {
    static func resolvedSupertypeDiagnostics(
        declarationKind: UInt8,
        bytes: [UInt8],
        candidateCount: Int
    ) -> [ResolvedSupertypeDiagnosticPlan]? {
        guard candidateCount >= 0,
              candidateCount <= 4_096,
              candidateCount <= Int.max / 17,
              bytes.count == candidateCount * 17,
              let result = runScan(ResolvedSupertypeDiagnosticsInput(
                  bytes: bytes,
                  declarationKind: UInt64(declarationKind),
                  candidateCount: UInt64(candidateCount)
              ), capacityBoost: candidateCount * 4)
        else {
            return nil
        }
        guard result.valid,
              result.diagnosticCount <= UInt64(candidateCount),
              result.words.count == Int(result.diagnosticCount) * 4
        else {
            return nil
        }

        var plan: [ResolvedSupertypeDiagnosticPlan] = []
        plan.reserveCapacity(Int(result.diagnosticCount))
        var previousIndex: UInt64?
        for offset in 0 ..< Int(result.diagnosticCount) {
            let base = offset * 4
            let indexWord = result.words[base]
            let kindWord = result.words[base + 1]
            let startWord = result.words[base + 2]
            let endWord = result.words[base + 3]
            guard indexWord < UInt64(candidateCount),
                  previousIndex.map({ indexWord > $0 }) ?? true,
                  kindWord == 1 || kindWord == 2,
                  startWord <= UInt64(Int.max),
                  endWord <= UInt64(Int.max),
                  startWord <= endWord
            else {
                return nil
            }
            let candidateIndex = Int(indexWord)
            plan.append(ResolvedSupertypeDiagnosticPlan(
                candidateIndex: candidateIndex,
                diagnosticKind: UInt8(kindWord),
                rangeStart: Int(startWord),
                rangeEnd: Int(endWord)
            ))
            previousIndex = indexWord
        }
        return plan
    }
}
