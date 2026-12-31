import CompilerJVMABI
import Foundation

extension LeanParser {
    private static let annotationConstantEntry = AnnotationConstantBorrowedMultiQueryScan(
        resolve: resolveFeatureSymbol
    )

    private struct AnnotationConstantInput {
        let ctx: TypeInferenceContext
        let names: KnownCompilerNames
        let folds: (ExprID) -> Bool

        func symbol(for expression: ExprID) -> SemanticSymbol? {
            ctx.sema.bindings.identifierSymbol(for: expression).flatMap { ctx.sema.symbols.symbol($0) }
        }

        func ownerKind(of symbol: SemanticSymbol?) -> SymbolKind? {
            guard let symbol,
                  let owner = ctx.sema.symbols.lookup(fqName: Array(symbol.fqName.dropLast())) else { return nil }
            return ctx.sema.symbols.symbol(owner)?.kind
        }
    }

    private enum AnnotationNodeShape: UInt64 {
        case invalid = 0, folded, nameRef, callableRef, call
    }

    private enum AnnotationNodeSymbolKindCode: UInt64 {
        case other = 0
        case field = 1, constructor = 2, `class` = 3, interface = 4
        case object = 5, enumClass = 6, annotationClass = 7, typeAlias = 8
    }

    private static func annotationSymbolKindCode(_ kind: SymbolKind?) -> UInt64 {
        kind?.annotationNodeSymbolKindCode ?? AnnotationNodeSymbolKindCode.other.rawValue
    }

    private static let readAnnotationNode: AnnotationConstantBorrowedMultiQueryScan.Query0 = { state, rawID in
        let input = state.assumingMemoryBound(to: AnnotationConstantInput.self).pointee
        let id = ExprID(rawValue: Int32(bitPattern: rawID))
        guard let expression = input.ctx.ast.arena.expr(id) else { return AnnotationNodeShape.invalid.rawValue }
        if input.folds(id) { return AnnotationNodeShape.folded.rawValue }

        // The low byte is the shape. Four symbol-kind nibbles and two flags follow it.
        // The high word stores the argument count.
        switch expression {
        case .nameRef:
            let symbol = input.symbol(for: id)
            return AnnotationNodeShape.nameRef.rawValue
                | (annotationSymbolKindCode(symbol?.kind) << 8)
                | (annotationSymbolKindCode(input.ownerKind(of: symbol)) << 12)
        case let .callableRef(receiver, member, _):
            guard member == input.names.className else { return AnnotationNodeShape.callableRef.rawValue }
            let receiverKind = receiver.flatMap { input.symbol(for: $0)?.kind }
            return AnnotationNodeShape.callableRef.rawValue
                | (annotationSymbolKindCode(receiverKind) << 8) | (1 << 24)
        case let .call(_, _, arguments, _), let .memberCall(_, _, _, arguments, _):
            let symbol = arguments.isEmpty ? input.symbol(for: id) : nil
            let callee = input.ctx.sema.bindings.callBinding(for: id).flatMap {
                input.ctx.sema.symbols.symbol($0.chosenCallee)
            }
            var word = AnnotationNodeShape.call.rawValue
                | (annotationSymbolKindCode(symbol?.kind) << 8)
                | (annotationSymbolKindCode(input.ownerKind(of: symbol)) << 12)
                | (annotationSymbolKindCode(callee?.kind) << 16)
                | (UInt64(arguments.count) << 32)
            if let callee {
                if callee.kind == .constructor {
                    word |= annotationSymbolKindCode(input.ownerKind(of: callee)) << 20
                }
                if callee.fqName.count == 2, callee.fqName.first == input.names.kotlin {
                    word |= 1 << 24
                }
                if input.names.arrayFactoryFunctionNames.contains(callee.name) {
                    word |= 1 << 25
                }
            }
            return word
        default:
            return AnnotationNodeShape.invalid.rawValue
        }
    }

    private static let readAnnotationArgument: AnnotationConstantBorrowedMultiQueryScan.Query1 = { state, rawID, index in
        let input = state.assumingMemoryBound(to: AnnotationConstantInput.self).pointee
        let id = ExprID(rawValue: Int32(bitPattern: rawID))
        switch input.ctx.ast.arena.expr(id) {
        case let .call(_, _, arguments, _), let .memberCall(_, _, _, arguments, _):
            if arguments.indices.contains(index) {
                return UInt32(bitPattern: arguments[index].expr.rawValue)
            }
        default:
            break
        }
        return UInt32(bitPattern: ExprID.invalid.rawValue)
    }

    static func annotationConstant(
        _ root: ExprID, ctx: TypeInferenceContext, folds: @escaping (ExprID) -> Bool
    ) -> Bool? {
        guard let check = annotationConstantEntry else { return nil }
        let input = AnnotationConstantInput(ctx: ctx, names: KnownCompilerNames(interner: ctx.interner), folds: folds)
        let result = withUnsafePointer(to: input) {
            check.call(UInt32(bitPattern: root.rawValue), UnsafeRawPointer($0), readAnnotationNode, readAnnotationArgument)
        }
        switch result {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }
}

extension LeanParser {
    struct AnnotationHead {
        let name: Range<Int>
        let useSiteTargetIndex: Int?
        let invalidUseSiteTargetIndex: Int?
    }

    private typealias EmitAnnotationHead = @convention(c) (UnsafeMutableRawPointer, Int, Int, Int, Int) -> Void
    private typealias ScanAnnotationHead = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, EmitAnnotationHead, Int, Int, UInt8
    ) -> UInt64

    private static let scanAnnotationHeadEntry = featureSymbol(
        "kswiftk_lean_parser_annotation_head", as: ScanAnnotationHead.self
    )

    private struct AnnotationHeadInput {
        let tokens: [Token]
        let interner: StringInterner
        var head: AnnotationHead?
    }

    private static let readAnnotationHeadToken: ReadToken = { state, index in
        let input = state.assumingMemoryBound(to: AnnotationHeadInput.self).pointee
        guard input.tokens.indices.contains(index) else { return TokenCode.eof.rawValue }

        let token = input.tokens[index]
        let code = tokenCode(token.kind).rawValue
        guard let text = AnnotationParsingSupport.tokenText(token, interner: input.interner) else {
            return code
        }
        return code | 512 | (SoftKeyword.useSiteTargetNames.contains(text) ? 1024 : 0)
    }

    private static let emitAnnotationHead: EmitAnnotationHead = { state, nameStart, nameEnd, target, invalidTarget in
        state.assumingMemoryBound(to: AnnotationHeadInput.self).pointee.head = AnnotationHead(
            name: nameStart ..< nameEnd,
            useSiteTargetIndex: target == 0 ? nil : target,
            invalidUseSiteTargetIndex: invalidTarget == 0 ? nil : invalidTarget
        )
    }

    static func scanAnnotationHead(
        _ tokens: [Token], at start: Int, interner: StringInterner, allowUseSiteTarget: Bool
    ) -> AnnotationHead? {
        guard tokens.indices.contains(start) else { return nil }
        let scan = requireLeanResult(scanAnnotationHeadEntry)
        var input = AnnotationHeadInput(tokens: tokens, interner: interner, head: nil)
        let status = withUnsafeMutablePointer(to: &input) { state in
            scan(
                UnsafeMutableRawPointer(state), readAnnotationHeadToken, emitAnnotationHead,
                tokens.count, start, allowUseSiteTarget ? 1 : 0
            )
        }
        _ = requireLeanResult(status == 0 ? status : nil)
        return input.head
    }
}

extension LeanParser {
    static func annotationMemberType(bytes: [UInt8], nodeCount: Int) -> Bool? {
        guard let result = runScan(AnnotationMemberTypeInput(
            bytes: bytes,
            nodeCount: UInt64(nodeCount)
        ), capacityBoost: 1), result.words.count == 1, result.words[0] <= 1 else {
            return nil
        }
        return result.words[0] == 1
    }
}


extension LeanParser {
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
        let result = requireLeanResult(runScan(AnnotationRetentionInput(words: input)))
        precondition(result.valid && result.words.count >= 2 && result.words.count <= 64,
                     "Invalid Lean annotation retention result")
        let output = result.words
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


extension LeanParser {
    /// Runs the Lean delimiter-stripping plan over the literal's UTF-8 bytes.
    /// Returns `(start, stop, isRaw)` byte offsets into the input, or nil when
    /// the literal has malformed delimiters.
    static func annotationStringLiteral(
        bytes: [UInt8]
    ) -> (start: Int, stop: Int, isRaw: Bool)?? {
        guard let result = runScan(AnnotationStringLiteralInput(
            bytes: bytes
        )), result.words.count == 4 else { return nil }
        let found = result.words[0]
        guard found <= 1 else { return nil }
        if found == 0 { return .some(nil) }
        guard result.words[2] <= UInt64(Int.max), result.words[3] <= UInt64(Int.max) else { return nil }
        let start = Int(result.words[2])
        let stop = Int(result.words[3])
        guard start <= stop, stop <= bytes.count else { return nil }
        return .some((start, stop, result.words[1] == 1))
    }
}

extension LeanParser {
    private typealias AnnotationSymbolQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, Int, Int) -> UInt64
    private typealias ResolveAnnotationSymbol = @convention(c) (
        UnsafeMutableRawPointer, AnnotationSymbolQuery, Int, Int, Int, UInt8, UInt8
    ) -> UInt64

    private static let resolveAnnotationSymbolEntry = featureSymbol(
        "kswiftk_lean_parser_resolve_annotation_symbol", as: ResolveAnnotationSymbol.self
    )

    private static let missingAnnotationSymbol = UInt64.max - 1

    private enum AnnotationSymbolOperation: UInt8 {
        case ownerDepth = 0
        case importHeader = 1
        case defaultImportCount = 2
        case lexical = 3
        case explicitImport = 4
        case samePackage = 5
        case importedMember = 6
        case qualifiedWildcardMember = 7
        case absolute = 8
        case defaultImport = 9
        case globalShortName = 10
    }

    private final class AnnotationSymbolLookup {
        let name: [InternedString]
        let file: ASTFile
        let owners: [[InternedString]]
        let symbols: SymbolTable
        let interner: StringInterner
        let annotationClass: ([InternedString]) -> SymbolID?
        let globalShortName: (InternedString) -> SymbolID?
        lazy var defaultPackages = TypeCheckScopeBuilder().makeDefaultImportPackages(interner: interner)

        init(
            name: [InternedString],
            file: ASTFile,
            owners: [[InternedString]],
            symbols: SymbolTable,
            interner: StringInterner,
            annotationClass: @escaping ([InternedString]) -> SymbolID?,
            globalShortName: @escaping (InternedString) -> SymbolID?
        ) {
            self.name = name
            self.file = file
            self.owners = owners
            self.symbols = symbols
            self.interner = interner
            self.annotationClass = annotationClass
            self.globalShortName = globalShortName
        }

        func query(_ operation: AnnotationSymbolOperation, index: Int, depth: Int) -> UInt64 {
            let symbol: SymbolID?
            switch operation {
            case .ownerDepth:
                return UInt64(owners[index].count)
            case .importHeader:
                let imported = file.imports[index]
                let matchesName = (imported.alias ?? imported.path.last) == name[0]
                return (matchesName ? 1 : 0) | (imported.isWildcard ? 2 : 0)
            case .defaultImportCount:
                return UInt64(defaultPackages.count)
            case .lexical:
                symbol = annotationClass(Array(owners[index].prefix(depth)) + name)
            case .explicitImport:
                symbol = annotationClass(file.imports[index].path + name.dropFirst())
            case .samePackage:
                symbol = annotationClass(file.packageFQName + name)
            case .importedMember:
                let imported = file.imports[index]
                guard symbols.importPathContributesMembers(imported.path, isWildcard: imported.isWildcard) else {
                    return missingAnnotationSymbol
                }
                symbol = annotationClass(imported.path + name)
            case .qualifiedWildcardMember:
                symbol = annotationClass(file.imports[index].path + name)
            case .absolute:
                symbol = annotationClass(name)
            case .defaultImport:
                symbol = annotationClass(defaultPackages[index] + name)
            case .globalShortName:
                symbol = globalShortName(name[0])
            }
            guard let symbol else { return missingAnnotationSymbol }
            return UInt64(UInt32(bitPattern: symbol.rawValue))
        }
    }

    // The synchronous bridge borrows the lookup state for the duration of the call.
    private static let queryAnnotationSymbol: AnnotationSymbolQuery = { state, opcode, index, depth in
        let lookup = Unmanaged<AnnotationSymbolLookup>.fromOpaque(state).takeUnretainedValue()
        guard let operation = AnnotationSymbolOperation(rawValue: opcode) else {
            preconditionFailure("Invalid Lean annotation symbol lookup operation")
        }
        return lookup.query(operation, index: index, depth: depth)
    }

    static func resolveAnnotationSymbol(
        name: [InternedString],
        in file: ASTFile,
        owners: [[InternedString]],
        symbols: SymbolTable,
        interner: StringInterner,
        allowGlobalShortNameFallback: Bool,
        annotationClass: @escaping ([InternedString]) -> SymbolID?,
        globalShortName: @escaping (InternedString) -> SymbolID?
    ) -> SymbolID? {
        guard let resolve = resolveAnnotationSymbolEntry else {
            preconditionFailure("Lean annotation symbol resolution is unavailable")
        }
        let lookup = AnnotationSymbolLookup(
            name: name, file: file, owners: owners, symbols: symbols, interner: interner,
            annotationClass: annotationClass, globalShortName: globalShortName
        )
        let result = withExtendedLifetime(lookup) {
            resolve(
                Unmanaged.passUnretained(lookup).toOpaque(), queryAnnotationSymbol,
                file.packageFQName.count, owners.count, file.imports.count,
                name.count > 1 ? 1 : 0, allowGlobalShortNameFallback ? 1 : 0
            )
        }
        if result == missingAnnotationSymbol { return nil }
        guard let rawID = UInt32(exactly: result) else {
            preconditionFailure("Lean annotation symbol resolution failed")
        }
        return SymbolID(rawValue: Int32(bitPattern: rawID))
    }
}


struct LeanAnnotationTypeArgumentDecision {
    enum Action {
        case skip
        case invalid
        case resolve
    }

    let action: Action
    let range: SourceRange?
}

struct LeanAnnotationTypeArgumentPlan {
    let expectedCount: Int
    let hasArityMismatch: Bool
    let lessThanRange: SourceRange
    let arguments: [LeanAnnotationTypeArgumentDecision]
}

extension LeanParser {
    /// Builds the annotation type-argument diagnostics and resolution plan in Lean.
    static func annotationTypeArgumentPlan(
        isTypeAlias: Bool,
        aliasParameterCount: Int,
        nominalParameterCount: Int,
        lessThanRange: SourceRange,
        arguments: [(variance: UInt8, bodyState: UInt8, isSingleStar: Bool, range: SourceRange?)]
    ) -> LeanAnnotationTypeArgumentPlan? {
        guard aliasParameterCount >= 0,
              nominalParameterCount >= 0,
              lessThanRange.start.offset >= 0,
              lessThanRange.end.offset >= lessThanRange.start.offset,
              arguments.count <= (Int.max - 5) / 4
        else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(arguments.count * 20)
        for argument in arguments {
            guard argument.variance <= 2,
                  argument.bodyState <= 3,
                  argument.range.map({
                      $0.start.file == lessThanRange.start.file
                          && $0.end.file == lessThanRange.start.file
                          && $0.start.offset >= 0
                          && $0.end.offset >= $0.start.offset
                  }) ?? true
            else { return nil }

            bytes.append(argument.variance)
            bytes.append(argument.bodyState)
            bytes.append(argument.isSingleStar ? 1 : 0)
            bytes.append(argument.range == nil ? 0 : 1)
            appendLittleEndian(UInt64(argument.range?.start.offset ?? 0), to: &bytes)
            appendLittleEndian(UInt64(argument.range?.end.offset ?? 0), to: &bytes)
        }

        guard let result = runScan(AnnotationTypeArgumentPlanInput(
            bytes: bytes,
            constructorKind: isTypeAlias ? 1 : 0,
            aliasParameterCount: UInt64(aliasParameterCount),
            nominalParameterCount: UInt64(nominalParameterCount),
            lessThanStart: UInt64(lessThanRange.start.offset),
            lessThanEnd: UInt64(lessThanRange.end.offset),
            argumentCount: UInt64(arguments.count)
        ), capacityBoost: arguments.count * 2 + 5),
              let expectedCountWord = result.words.first,
              expectedCountWord <= UInt64(Int.max),
              result.words.count == 5 + arguments.count * 4,
              result.words[1] <= 1,
              result.words[2] == UInt64(lessThanRange.start.offset),
              result.words[3] == UInt64(lessThanRange.end.offset),
              result.words[4] == UInt64(arguments.count)
        else { return nil }

        var decisions: [LeanAnnotationTypeArgumentDecision] = []
        decisions.reserveCapacity(arguments.count)
        for index in arguments.indices {
            let offset = 5 + index * 4
            let action: LeanAnnotationTypeArgumentDecision.Action
            switch result.words[offset] {
            case 0: action = .skip
            case 1: action = .invalid
            case 2: action = .resolve
            default: return nil
            }

            let hasRangeWord = result.words[offset + 1]
            let rangeStart = result.words[offset + 2]
            let rangeEnd = result.words[offset + 3]
            guard hasRangeWord <= 1,
                  rangeStart <= UInt64(Int.max),
                  rangeEnd <= UInt64(Int.max),
                  rangeStart <= rangeEnd
            else { return nil }
            let inputRange = arguments[index].range
            guard (hasRangeWord == 1) == (inputRange != nil),
                  rangeStart == UInt64(inputRange?.start.offset ?? 0),
                  rangeEnd == UInt64(inputRange?.end.offset ?? 0)
            else { return nil }
            decisions.append(LeanAnnotationTypeArgumentDecision(action: action, range: inputRange))
        }

        return LeanAnnotationTypeArgumentPlan(
            expectedCount: Int(expectedCountWord),
            hasArityMismatch: result.words[1] == 1,
            lessThanRange: lessThanRange,
            arguments: decisions
        )
    }

    private static func appendLittleEndian(_ value: UInt64, to bytes: inout [UInt8]) {
        for shift in stride(from: 0, to: 64, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }
}

extension LeanParser {
    private static let annotationTypeArgumentEndEntry = BorrowedTokenStartScan.annotationTypeArgumentEnd(
        resolve: resolveFeatureSymbol
    )

    static func annotationTypeArgumentRanges(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Range<Int>]? {
        guard !tokens.isEmpty else { return [] }
        guard let scan = annotationTypeArgumentEndEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state -> [Range<Int>]? in
                var ranges: [Range<Int>] = []
                var offset = 0
                while offset < buffer.count {
                    let result = scan.call(
                        UnsafeMutableRawPointer(mutating: state), readBalancedDelimiterToken, buffer.count, offset
                    )
                    guard let end = Int(exactly: result), end >= offset, end <= buffer.count,
                          end == buffer.count || buffer[end].kind == .symbol(.comma)
                    else {
                        reportUnavailable(diagnostics, at: buffer[offset].range)
                        return nil
                    }
                    ranges.append((tokens.startIndex + offset)..<(tokens.startIndex + end))
                    if end == buffer.count { break }
                    offset = end + 1
                }
                return ranges
            }
        }
    }
}


struct JVMAnnotationArgumentMappingFact: Equatable {
    let boundParameterIndex: Int?
    let isSpread: Bool
}

enum JVMAnnotationArgumentMappingInvalidReason: UInt64, Equatable {
    case spread = 1
    case outOfRange = 2
    case duplicate = 3
    case missingSymbol = 4
}

enum JVMAnnotationArgumentMappingRow: Equatable {
    case valid(Int)
    case invalid(parameter: Int, reason: JVMAnnotationArgumentMappingInvalidReason)
}

struct JVMAnnotationArgumentMappingPlan: Equatable {
    let complete: Bool
    let rows: [JVMAnnotationArgumentMappingRow]
}

extension LeanParser {
    /// Plans JVM annotation-constructor argument targets in source order. The
    /// Lean result contains the valid prefix plus at most one final invalid
    /// row, matching the production guard's first failure.
    static func jvmAnnotationArgumentMapping(
        parameterSymbolPresent: [Bool],
        arguments: [JVMAnnotationArgumentMappingFact]
    ) -> JVMAnnotationArgumentMappingPlan? {
        var words: [UInt64] = parameterSymbolPresent.map { $0 ? 1 : 0 }
        words.reserveCapacity(parameterSymbolPresent.count + arguments.count * 3)
        for argument in arguments {
            if let bound = argument.boundParameterIndex {
                guard let encoded = UInt64(exactly: bound) else { return nil }
                words.append(1)
                words.append(encoded)
            } else {
                words.append(0)
                words.append(0)
            }
            words.append(argument.isSpread ? 1 : 0)
        }

        guard let result = runScan(JVMAnnotationArgumentMappingInput(
            words: words,
            argumentCount: UInt64(arguments.count),
            valueParameterCount: UInt64(parameterSymbolPresent.count)
        )) else { return nil }
        return decodeJVMAnnotationArgumentMapping(
            result.words,
            argumentCount: arguments.count,
            parameterCount: parameterSymbolPresent.count
        )
    }

    private static func decodeJVMAnnotationArgumentMapping(
        _ output: [UInt64],
        argumentCount: Int,
        parameterCount: Int
    ) -> JVMAnnotationArgumentMappingPlan? {
        guard output.count >= 2 else { return nil }
        let completeWord = output[0]
        guard completeWord == 0 || completeWord == 1,
              let rowCount = Int(exactly: output[1]),
              rowCount <= argumentCount,
              output.count == 2 + rowCount * 3
        else { return nil }

        var rows: [JVMAnnotationArgumentMappingRow] = []
        rows.reserveCapacity(rowCount)
        for rowIndex in 0 ..< rowCount {
            let base = 2 + rowIndex * 3
            let validWord = output[base]
            guard validWord == 0 || validWord == 1,
                  let parameter = Int(exactly: output[base + 1])
            else { return nil }
            if validWord == 1 {
                guard output[base + 2] == 0, parameter < parameterCount else { return nil }
                rows.append(.valid(parameter))
            } else {
                guard rowIndex == rowCount - 1,
                      let reason = JVMAnnotationArgumentMappingInvalidReason(rawValue: output[base + 2])
                else { return nil }
                rows.append(.invalid(parameter: parameter, reason: reason))
            }
        }

        let complete = completeWord == 1
        if complete {
            guard rowCount == argumentCount, rows.allSatisfy({ row in
                if case .valid = row { return true }
                return false
            })
            else { return nil }
        } else {
            guard rowCount > 0, let last = rows.last, case .invalid = last else { return nil }
        }
        return JVMAnnotationArgumentMappingPlan(complete: complete, rows: rows)
    }
}

extension LeanParser {
    private enum JVMAnnotationPrimitiveDecision: UInt8 {
        case reject = 0
        case keep = 1
        case widenToLong = 2
        case byte = 66
        case char = 67
        case short = 83
    }

    private static let jvmAnnotationPrimitiveBinding = JVMAnnotationPrimitiveScalar(resolve: resolveFeatureSymbol)

    static func checkedJVMAnnotationPrimitive(
        _ value: JVMAnnotationValue, type: JVMValueType
    ) throws -> JVMAnnotationValue? {
        let source: (tag: UInt8, isTaggedIntegral: UInt8, number: Int32) = switch value {
        case let .constant(.int(number)): (UInt8(ascii: "I"), 0, number)
        case .constant(.long): (UInt8(ascii: "J"), 0, 0)
        case .constant(.float): (UInt8(ascii: "F"), 0, 0)
        case .constant(.double): (UInt8(ascii: "D"), 0, 0)
        case .constant(.boolean): (UInt8(ascii: "Z"), 0, 0)
        case .constant(.string): (UInt8(ascii: "s"), 0, 0)
        case let .integral(number, tag): (tag, 1, number)
        default: (0, 0, 0)
        }
        let target: UInt8 = switch type {
        case .int: UInt8(ascii: "I")
        case .long: UInt8(ascii: "J")
        case .float: UInt8(ascii: "F")
        case .double: UInt8(ascii: "D")
        case .boolean: UInt8(ascii: "Z")
        case .byte: UInt8(ascii: "B")
        case .char: UInt8(ascii: "C")
        case .short: UInt8(ascii: "S")
        case .string, .reference("java/lang/String", _, _): UInt8(ascii: "s")
        default: 0
        }
        let input = JVMAnnotationPrimitiveInput(
            sourceTag: source.tag,
            targetTag: target,
            isTaggedIntegral: source.isTaggedIntegral,
            intBits: UInt32(bitPattern: source.number)
        )
        guard let result = jvmAnnotationPrimitiveBinding?.call(input),
              let decision = JVMAnnotationPrimitiveDecision(rawValue: result.decision)
        else {
            throw JVMFrontendError(
                message: "Unable to run the bundled Lean JVM annotation primitive checker. Build it with Scripts/build_lean.sh and rebuild the compiler."
            )
        }
        switch decision {
        case .reject: return nil
        case .keep: return value
        case .widenToLong: return .constant(.long(Int64(source.number)))
        case .byte, .char, .short: return .integral(source.number, decision.rawValue)
        }
    }
}

extension LeanParser {
    static func jvmAnnotationProxyMemberOrder(defaultedNames: [String?]) -> [Int]? {
        guard !defaultedNames.isEmpty else { return [] }
        var input = [UInt64(defaultedNames.count)]
        for name in defaultedNames {
            if let name {
                input.append(UInt64(name.utf16.count) + 1)
                input.append(contentsOf: name.utf16.lazy.map(UInt64.init))
            } else {
                input.append(0)
            }
        }
        let count = defaultedNames.count
        guard let result = runScan(JVMAnnotationProxyOrderInput(words: input)),
              result.valid, result.order.count == count,
              result.order.allSatisfy({ $0 < UInt64(count) }) else { return nil }
        return result.order.map(Int.init)
    }
}

package enum LeanJVMRawAnnotation {
    private static let jvmAnnotationValueEntry =
        JVMAnnotationValueBorrowedByteQuery(resolve: LeanParser.resolveFeatureSymbol)
    private static let jvmAnnotationConstantEntry =
        JVMAnnotationConstantBorrowedByteQuery(resolve: LeanParser.resolveFeatureSymbol)

    enum JVMAnnotationEntryKind: UInt8 {
        case constant = 1
        case annotation = 64
        case byte = 66
        case char = 67
        case short = 83
        case boolean = 90
        case array = 91
        case classType = 99
        case enumEntry = 101
        case string = 115
    }

    struct JVMAnnotationEntry {
        private let word: UInt64

        init(_ word: UInt64) {
            self.word = word
        }

        var kind: JVMAnnotationEntryKind { requireLeanResult(JVMAnnotationEntryKind(rawValue: UInt8(truncatingIfNeeded: word))) }
        var first: Int { Int(UInt16(truncatingIfNeeded: word >> 8)) }
        var second: Int { Int(UInt16(truncatingIfNeeded: word >> 24)) }
        var name: Int { Int(UInt16(truncatingIfNeeded: word >> 40)) }
    }

    static func scanJVMAnnotationValue(
        _ bytes: ArraySlice<UInt8>, skip: Bool
    ) -> (consumed: Int, entries: [JVMAnnotationEntry])? {
        let scan = requireLeanResult(jvmAnnotationValueEntry)
        var entries: [JVMAnnotationEntry] = []
        let consumed = bytes.withUnsafeBufferPointer { buffer in
            withUnsafeMutablePointer(to: &entries) { output in
                scan.call(buffer.baseAddress, buffer.count, skip ? 1 : 0, output) { context, word in
                    context.assumingMemoryBound(to: [JVMAnnotationEntry].self).pointee.append(JVMAnnotationEntry(word))
                }
            }
        }
        precondition(consumed <= UInt(bytes.count), "Invalid Lean JVM annotation scan result")
        guard consumed != 0 else { return nil }
        return (Int(consumed), entries)
    }

    package static func readJVMAnnotationConstant(_ bytes: ArraySlice<UInt8>, wide: Bool) -> UInt64 {
        let read = requireLeanResult(jvmAnnotationConstantEntry)
        var bits: UInt64 = 0
        let status = bytes.withUnsafeBufferPointer { buffer in
            read.call(buffer.baseAddress, buffer.count, wide ? 1 : 0, &bits)
        }
        precondition(status == 1, "Invalid Lean JVM annotation constant result")
        return bits
    }
    package static func skip(_ bytes: ArraySlice<UInt8>) -> Int? {
        scanJVMAnnotationValue(bytes, skip: true)?.consumed
    }

    package static func decode(
        _ bytes: ArraySlice<UInt8>, strings: [Int: String],
        constants: [Int: CompilerJVMABI.JVMFieldConstant]
    ) throws -> (consumed: Int, value: JVMAnnotationValue)? {
        guard let scan = scanJVMAnnotationValue(bytes, skip: false) else { return nil }
        var entries = scan.entries.makeIterator()
        let value = try resolveAnnotationValue(
            requireLeanResult(entries.next()), entries: &entries, strings: strings, constants: constants
        )
        return (scan.consumed, value)
    }

    private static func resolveAnnotationValue(
        _ entry: JVMAnnotationEntry, entries: inout IndexingIterator<[JVMAnnotationEntry]>,
        strings: [Int: String], constants: [Int: CompilerJVMABI.JVMFieldConstant]
    ) throws -> JVMAnnotationValue {
        func text(_ index: Int) throws -> String {
            guard let string = strings[index] else { throw CompilerJVMABI.JVMClassfileFormatError() }
            return string
        }
        switch entry.kind {
        case .constant:
            guard let value = constants[entry.first] else { throw CompilerJVMABI.JVMClassfileFormatError() }
            switch value {
            case let .int(number): return .constant(.int(number))
            case let .long(number): return .constant(.long(number))
            case let .float(number): return .constant(.float(number))
            case let .double(number): return .constant(.double(number))
            case let .string(string): return .constant(.string(string))
            }
        case .byte, .char, .short:
            guard case let .int(value)? = constants[entry.first] else { throw CompilerJVMABI.JVMClassfileFormatError() }
            return .integral(value, entry.kind.rawValue)
        case .boolean:
            guard case let .int(value)? = constants[entry.first] else { throw CompilerJVMABI.JVMClassfileFormatError() }
            return .constant(.boolean(value != 0))
        case .string:
            if let string = strings[entry.first] { return .constant(.string(string)) }
            guard case let .string(string)? = constants[entry.first] else { throw CompilerJVMABI.JVMClassfileFormatError() }
            return .constant(.string(string))
        case .enumEntry:
            return .enumEntry(try text(entry.first), try text(entry.second))
        case .classType:
            return .classType(try text(entry.first))
        case .annotation:
            let descriptor = try text(entry.first)
            let values = try (0..<entry.second).map { _ in
                let member = requireLeanResult(entries.next())
                return (try text(member.name), try resolveAnnotationValue(member, entries: &entries, strings: strings, constants: constants))
            }
            return .annotation(JVMAnnotation(descriptor: descriptor, values: values))
        case .array:
            return .array(try (0..<entry.first).map { _ in
                try resolveAnnotationValue(requireLeanResult(entries.next()), entries: &entries, strings: strings, constants: constants)
            })
        }
    }

}


extension LeanParser {
    enum JVMRepeatableAnnotationItem {
        case single(Int)
        case container([Int])
    }

    enum JVMRepeatableAnnotationPlan {
        case items([JVMRepeatableAnnotationItem])
        case missingContainer(descriptor: UInt64)
        case explicitContainerMixed(descriptor: UInt64)
    }

    /// Runs the Lean repeatable-annotation grouping plan over interned
    /// descriptor ids. `containerIds` is indexed by descriptor id - 1 and
    /// uses 0 for descriptors without a container.
    static func repeatableAnnotationPlan(
        descriptorIds: [UInt64], containerIds: [UInt64]
    ) -> JVMRepeatableAnnotationPlan? {
        var values: [UInt64] = [UInt64(descriptorIds.count)]
        values.append(contentsOf: descriptorIds)
        values.append(UInt64(containerIds.count))
        values.append(contentsOf: containerIds)
        guard let result = runScan(JVMRepeatableAnnotationsInput(values: values)),
              result.valid == 1
        else { return nil }
        switch result.error {
        case 1:
            return .missingContainer(descriptor: result.errorDescriptor)
        case 2:
            return .explicitContainerMixed(descriptor: result.errorDescriptor)
        case 0:
            break
        default:
            return nil
        }
        var items: [JVMRepeatableAnnotationItem] = []
        var cursor = 0
        let flat = result.items
        while cursor < flat.count {
            guard cursor + 1 < flat.count else { return nil }
            let kind = flat[cursor]
            if kind == 0 {
                guard flat[cursor + 1] <= UInt64(Int.max) else { return nil }
                items.append(.single(Int(flat[cursor + 1])))
                cursor += 2
            } else if kind == 1 {
                let memberCount = flat[cursor + 1]
                guard memberCount <= UInt64(Int.max) else { return nil }
                let count = Int(memberCount)
                guard cursor + 2 + count <= flat.count else { return nil }
                var members: [Int] = []
                members.reserveCapacity(count)
                for index in 0 ..< count {
                    let member = flat[cursor + 2 + index]
                    guard member <= UInt64(Int.max) else { return nil }
                    members.append(Int(member))
                }
                items.append(.container(members))
                cursor += 2 + count
            } else {
                return nil
            }
        }
        guard cursor == flat.count else { return nil }
        return .items(items)
    }
}
