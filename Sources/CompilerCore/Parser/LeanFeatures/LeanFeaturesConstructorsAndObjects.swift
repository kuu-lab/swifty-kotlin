import Foundation

// MARK: - ClassBodyInitOrder

enum ClassBodyInitKind: UInt8 {
    case ignored = 0
    case property = 1
    case initBlock = 2
}

extension LeanParser {
    static func classBodyInitOrder(
        kinds: [ClassBodyInitKind],
        constructorPropertyCount: Int
    ) -> [ClassBodyInitMember]? {
        let capacity = kinds.count * 2
        guard let result = runScan(
            ClassBodyInitOrderInput(
                kinds: kinds.map(\.rawValue),
                constructorPropertyCount: UInt64(constructorPropertyCount)
            ),
            capacityBoost: capacity
        ), result.words.count <= capacity, result.words.count.isMultiple(of: 2) else { return nil }

        var order: [ClassBodyInitMember] = []
        order.reserveCapacity(result.words.count / 2)
        for offset in stride(from: 0, to: result.words.count, by: 2) {
            guard let tag = UInt8(exactly: result.words[offset]),
                  let kind = ClassBodyInitKind(rawValue: tag),
                  let index = Int(exactly: result.words[offset + 1]) else { return nil }
            switch kind {
            case .property: order.append(.property(index))
            case .initBlock: order.append(.initBlock(index))
            case .ignored: return nil
            }
        }
        return order
    }
}

// MARK: - ClassConstructorCandidates

extension LeanParser {
    struct ExistingClassCallCandidate {
        let parameterTypes: [TypeID]?
        let otherClassConstructor: Bool
        let hidden: Bool
        let lowPriority: Bool
        let companionInvoke: Bool
    }

    static func selectClassConstructorCandidates(
        existing: [ExistingClassCallCandidate],
        constructorParameterTypes: [[TypeID]?]
    ) -> (retained: [Int], appended: [Int])? {
        var signatureKeys: [[TypeID]: UInt64] = [:]
        func signatureKey(_ types: [TypeID]?) -> UInt64 {
            guard let types else { return 0 }
            if let key = signatureKeys[types] { return key }
            let key = UInt64(signatureKeys.count) + 1
            signatureKeys[types] = key
            return key
        }

        var words: [UInt64] = []
        words.reserveCapacity(existing.count * 2 + constructorParameterTypes.count)
        for candidate in existing {
            var flags: UInt64 = 0
            if candidate.otherClassConstructor { flags |= 1 }
            if candidate.hidden { flags |= 2 }
            if candidate.lowPriority { flags |= 4 }
            if candidate.companionInvoke { flags |= 8 }
            words.append(signatureKey(candidate.parameterTypes))
            words.append(flags)
        }
        words.append(contentsOf: constructorParameterTypes.map(signatureKey))

        guard let result = runScan(ClassConstructorCandidatesInput(
            words: words, existingCount: UInt64(existing.count)
        )), let retainedCount = result.words.first,
              retainedCount <= UInt64(result.words.count - 1),
              let retained = orderedPositions(
                  result.words.dropFirst().prefix(Int(retainedCount)), count: existing.count
              ),
              let appended = orderedPositions(
                  result.words.dropFirst(Int(retainedCount) + 1), count: constructorParameterTypes.count
              )
        else { return nil }
        return (retained, appended)
    }

    static func selectAfterInheritedConstructorProbe(
        outerFallbackMembership: [Bool], hasViableInherited: Bool
    ) -> [Int]? {
        guard let result = runScan(InheritedConstructorFallbackInput(
            words: outerFallbackMembership.map { $0 ? 1 : 0 },
            hasViableInherited: hasViableInherited ? 1 : 0
        )) else { return nil }
        return orderedPositions(result.words[...], count: outerFallbackMembership.count)
    }

    private static func orderedPositions(_ words: ArraySlice<UInt64>, count: Int) -> [Int]? {
        var result: [Int] = []
        result.reserveCapacity(words.count)
        for word in words {
            guard word < UInt64(count), result.last.map({ UInt64($0) < word }) ?? true else {
                return nil
            }
            result.append(Int(word))
        }
        return result
    }
}

// MARK: - ConstructorFunctionConflict

extension LeanParser {
    enum ConstructorFunctionComparison: UInt8 {
        case excluded = 0
        case constructor = 1
        case source = 2
        case sourceThenJVMErased = 3

        func matches(source: () -> Bool, jvmErased: () -> Bool) -> Bool {
            switch self {
            case .excluded, .constructor: false
            case .source: source()
            case .sourceThenJVMErased: source() || jvmErased()
            }
        }
    }

    static func constructorFunctionComparison(
        _ input: ConstructorFunctionConflictInput
    ) -> ConstructorFunctionComparison? {
        guard let result = constructorFunctionConflictBinding?.call(input) else { return nil }
        return ConstructorFunctionComparison(rawValue: result.comparison)
    }

    private static let constructorFunctionConflictBinding =
        ConstructorFunctionConflictScalar(resolve: resolveFeatureSymbol)
}

// MARK: - ConstructorThisReceivers

extension LeanParser {
    static func constructorThisReceiverOffsets(
        sources: [(type: TypeID?, companionType: TypeID?)],
        implicitStackCount: Int,
        errorType: TypeID
    ) -> [Int]? {
        func encode(_ type: TypeID?) -> UInt64 {
            type.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max
        }

        guard sources.count >= 2, (0 ... sources.count - 2).contains(implicitStackCount) else { return nil }
        let types = sources.flatMap { [encode($0.type), encode($0.companionType)] }
        guard let result = runScan(ConstructorThisReceiverTowerInput(
            types: types,
            errorType: encode(errorType),
            implicitStackCount: UInt64(implicitStackCount)
        )), result.offsets.allSatisfy({ $0 < UInt64(types.count) && types[Int($0)] != .max })
        else { return nil }
        return result.offsets.map(Int.init)
    }

    static func firstCompatibleConstructorThisReceiver(_ compatibility: [UInt8]) -> Int?? {
        guard let result = runScan(ConstructorThisReceiverSelectionInput(compatibility: compatibility)),
              result.offset <= UInt64(compatibility.count)
        else { return nil }
        return .some(result.offset == UInt64(compatibility.count) ? nil : Int(result.offset))
    }
}

// MARK: - LocalObjectSupport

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

extension LeanParser {
    private typealias ScanLocalNominalHeader = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    private static let scanLocalNominalHeaderEntry = featureSymbol(
        "kswiftk_lean_parser_local_nominal_header", as: ScanLocalNominalHeader.self
    )

    struct LocalNominalHeader: Equatable {
        let index: Int
        let hasName: Bool
    }

    private struct LocalNominalHeaderInput {
        let tokens: [Token]
        let interner: StringInterner
    }

    private static let readLocalNominalHeaderToken: ReadToken = { state, index in
        let input = state.assumingMemoryBound(to: LocalNominalHeaderInput.self).pointee
        let token = input.tokens[index]
        let code: TokenCode = switch token.kind {
        case .keyword(.class): .classKeyword
        case .keyword(.enum): .enumKeyword
        case .keyword(.typealias): .typeAliasKeyword
        case .eof: .other
        default: tokenCode(token.kind)
        }
        var word = code.rawValue
        if let text = AnnotationParsingSupport.tokenText(token, interner: input.interner) {
            word |= 512
            if SoftKeyword.useSiteTargetNames.contains(text) { word |= 1024 }
        }
        if token.kind.isLabelName { word |= 2048 }
        if TypeRefParserCore.isDeclarationNameToken(token.kind) { word |= 4096 }
        return word
    }

    static func scanLocalNominalHeader(
        _ tokens: [Token], from start: Int = 0, interner: StringInterner
    ) -> LocalNominalHeader? {
        guard tokens.indices.contains(start) else { return nil }
        let scan = requireLeanResult(scanLocalNominalHeaderEntry)
        var input = LocalNominalHeaderInput(tokens: tokens, interner: interner)
        let result = withUnsafeMutablePointer(to: &input) { state in
            scan(UnsafeMutableRawPointer(state), readLocalNominalHeaderToken, tokens.count, start)
        }
        guard result != 0 else { return nil }
        let index = Int((result - 1) / 2)
        precondition((start ..< tokens.count).contains(index), "Invalid Lean local nominal header index")
        return LocalNominalHeader(index: index, hasName: result.isMultiple(of: 2))
    }
}

extension LeanParser {
    enum LocalOperatorExtensionFact: Int {
        case hasLocalBinding = 0
        case hasSymbol
        case isFunction
        case isLocalFunction
        case isOperatorFunction
        case hasSignature
        case hasDeclaredReceiver
        case declaresExtensionReceiver
        case isHidden
        case isAccessible
        case isReplacedExpect
        case receiverMatches
        case isViable
    }

    private typealias LocalOperatorExtensionQuery = @convention(c) (UnsafeRawPointer, Int, Int) -> UInt8
    private typealias LocalOperatorExtensionEntry = @convention(c) (
        UInt8, UInt8, Int, UnsafeRawPointer, LocalOperatorExtensionQuery,
        UnsafeMutablePointer<UInt64>?, Int
    ) -> UInt64

    private static let localOperatorExtensionEntry = featureSymbol(
        "kswiftk_lean_parser_local_operator_extension", as: LocalOperatorExtensionEntry.self
    )

    static func localOperatorExtensionSelection(
        candidateCount: Int,
        receiverIsError: Bool,
        hasCall: Bool,
        query: (Int, LocalOperatorExtensionFact) -> Bool
    ) -> [Int]? {
        guard let entry = localOperatorExtensionEntry, candidateCount >= 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: max(1, candidateCount))
        let count = withoutActuallyEscaping(query) { callback in
            withUnsafePointer(to: callback) { state in
                output.withUnsafeMutableBufferPointer { buffer in
                    entry(
                        receiverIsError ? 1 : 0,
                        hasCall ? 1 : 0,
                        candidateCount,
                        state,
                        { state, candidate, fact in
                            let query = state.assumingMemoryBound(
                                to: ((Int, LocalOperatorExtensionFact) -> Bool).self
                            ).pointee
                            guard let fact = LocalOperatorExtensionFact(rawValue: fact) else { return 0 }
                            return query(candidate, fact) ? 1 : 0
                        },
                        buffer.baseAddress,
                        buffer.count
                    )
                }
            }
        }
        guard count != UInt64.max, count <= UInt64(candidateCount) else { return nil }
        let positions = output[..<Int(count)].map(Int.init)
        guard positions.allSatisfy({ $0 >= 0 && $0 < candidateCount }) else { return nil }
        return positions
    }
}

extension LeanParser {
    private typealias ImportedObjectDispatchQuery = @convention(c) (
        UnsafeMutableRawPointer, UInt8, UInt64, UInt64
    ) -> UInt64

    private typealias ResolveImportedObjectDispatch = @convention(c) (
        UnsafePointer<UInt64>?, UInt64, Int, Int, UnsafeMutableRawPointer, ImportedObjectDispatchQuery
    ) -> UInt64

    private static let resolveImportedObjectDispatch = featureSymbol(
        "kswiftk_lean_parser_imported_object_dispatch_receivers", as: ResolveImportedObjectDispatch.self
    )

    static func importedObjectDispatchReceivers(
        named name: InternedString,
        imports: [ImportDecl],
        candidates: [SymbolID],
        symbols: SymbolTable,
        types: TypeSystem
    ) -> [SymbolID: SymbolID] {
        guard !imports.isEmpty, !candidates.isEmpty else { return [:] }
        var lookup = ImportedObjectDispatchLookup(imports: imports, symbols: symbols, types: types)
        var words: [UInt64] = []
        words.reserveCapacity(3 * imports.count + candidates.count)
        // Each import supplies its wildcard flag, final path segment and alias. Candidate IDs follow.
        for decl in imports {
            words.append(decl.isWildcard ? 1 : 0)
            words.append(ImportedObjectDispatchLookup.encode(decl.path.last?.rawValue))
            words.append(ImportedObjectDispatchLookup.encode(decl.alias?.rawValue))
        }
        words.append(contentsOf: candidates.lazy.map { ImportedObjectDispatchLookup.encode($0.rawValue) })

        let resolve = requireLeanResult(resolveImportedObjectDispatch)
        let status = withUnsafeMutablePointer(to: &lookup) { lookup in
            words.withUnsafeBufferPointer { buffer in
                resolve(
                    buffer.baseAddress, ImportedObjectDispatchLookup.encode(name.rawValue),
                    imports.count, candidates.count, UnsafeMutableRawPointer(lookup), queryImportedObjectDispatch
                )
            }
        }
        precondition(status == 1, "Invalid Lean imported object dispatch receiver result")
        return lookup.receivers
    }

    private static let queryImportedObjectDispatch: ImportedObjectDispatchQuery = { context, operation, first, second in
        context.assumingMemoryBound(to: ImportedObjectDispatchLookup.self).pointee.query(
            operation, first, second
        )
    }
}

private struct ImportedObjectDispatchLookup {
    private enum Operation: UInt8 {
        case functionName = 0
        case accessorProperty = 1
        case parent = 2
        case isProperty = 3
        case symbolName = 4
        case extensionOwner = 5
        case isDispatchOwner = 6
        case lookupImport = 7
        case isJavaMethod = 8
        case companion = 9
        case derivedObject = 10
        case recordReceiver = 11
    }

    let imports: [ImportDecl]
    let symbols: SymbolTable
    let types: TypeSystem
    private var importedSymbols: [SymbolID] = []
    private(set) var receivers: [SymbolID: SymbolID] = [:]

    init(imports: [ImportDecl], symbols: SymbolTable, types: TypeSystem) {
        self.imports = imports
        self.symbols = symbols
        self.types = types
    }

    static func encode(_ id: Int32?) -> UInt64 {
        id.map { UInt64(UInt32(bitPattern: $0)) + 1 } ?? 0
    }

    private static func decodeSymbol(_ word: UInt64) -> SymbolID {
        SymbolID(rawValue: Int32(bitPattern: UInt32(word - 1)))
    }

    mutating func query(_ operation: UInt8, _ first: UInt64, _ second: UInt64) -> UInt64 {
        guard let operation = Operation(rawValue: operation) else {
            preconditionFailure("Invalid Lean imported object dispatch receiver query")
        }
        switch operation {
        case .functionName:
            let symbol = symbols.symbol(Self.decodeSymbol(first))
            return symbol?.kind == .function ? Self.encode(symbol?.name.rawValue) : 0
        case .accessorProperty:
            return Self.encode(symbols.accessorOwnerProperty(for: Self.decodeSymbol(first))?.rawValue)
        case .parent:
            return Self.encode(symbols.parentSymbol(for: Self.decodeSymbol(first))?.rawValue)
        case .isProperty:
            return symbols.symbol(Self.decodeSymbol(first))?.kind == .property ? 1 : 0
        case .symbolName:
            return Self.encode(symbols.symbol(Self.decodeSymbol(first))?.name.rawValue)
        case .extensionOwner:
            return Self.encode(symbols.memberExtensionOwnerSymbol(for: Self.decodeSymbol(first))?.rawValue)
        case .isDispatchOwner:
            switch symbols.symbol(Self.decodeSymbol(first))?.kind {
            case .class, .interface, .object: return 1
            default: return 0
            }
        case .lookupImport:
            let path = imports[Int(first)].path
            importedSymbols = symbols.lookupAll(fqName: second == 0 ? path : Array(path.dropLast()))
            return UInt64(importedSymbols.count)
        case .isJavaMethod:
            return symbols.isJVMJavaMethod(Self.decodeSymbol(first)) ? 1 : 0
        case .companion:
            return Self.encode(symbols.companionObjectSymbolIfKnown(for: importedSymbols[Int(first)])?.rawValue)
        case .derivedObject:
            let symbol = importedSymbols[Int(first)]
            guard symbols.symbol(symbol)?.kind == .object,
                  types.isNominalSubtypeSymbol(symbol, of: Self.decodeSymbol(second))
            else { return 0 }
            return Self.encode(symbol.rawValue)
        case .recordReceiver:
            receivers[Self.decodeSymbol(first)] = Self.decodeSymbol(second)
            return 0
        }
    }
}

extension LeanParser {
    /// Runs the Lean object-literal accessor scan.
    /// Input: `[count, startIdx, allowIncomplete, tokenWords...]`;
    /// returns the 1-based accessor index or 0.
    static func objectAccessorScan(_ input: [UInt64]) -> Int? {
        guard input.count >= 3 else { return nil }
        guard let result = runScan(ObjectAccessorScanInput(
            tokens: Array(input.dropFirst(3)),
            startIndex: input[1],
            allowIncomplete: input[2] == 0 ? 0 : 1
        )) else { return nil }
        return Int(result.position)
    }
}

extension LeanParser {
    static func objectLiteralMemberRanges(_ input: [UInt64], maximumRanges: Int) -> [(Int, Int)]? {
        guard input.count >= 2 else { return nil }
        guard let result = runScan(
            ObjectLiteralMemberRangesInput(words: input),
            capacityBoost: 1 + maximumRanges * 2 + 4
        ), result.valid != 0 else { return nil }
        let output = result.output
        let writtenCount = output.count
        guard writtenCount >= 1, writtenCount <= 1 + maximumRanges * 2 else { return nil }
        let rangeCount = Int(output[0])
        guard writtenCount == 1 + rangeCount * 2 else { return nil }
        var ranges: [(Int, Int)] = []
        ranges.reserveCapacity(rangeCount)
        for index in 0..<rangeCount {
            ranges.append((Int(output[1 + index * 2]), Int(output[2 + index * 2])))
        }
        return ranges
    }
}

private final class ObjectLiteralOperatorLookup {
    let symbols: SymbolTable
    var parentIDs: [SymbolID] = []
    var candidateIDs: [SymbolID] = []

    init(symbols: SymbolTable) {
        self.symbols = symbols
    }

    func parent(at index: UInt64, of owner: SymbolID) -> UInt64 {
        if index == 0 {
            parentIDs = symbols.symbol(owner) == nil ? [] : symbols.directSupertypes(for: owner)
        }
        guard index < parentIDs.count else { return UInt64.max }
        return UInt64(UInt32(bitPattern: parentIDs[Int(index)].rawValue))
    }

    enum CandidateField: UInt8 {
        case header = 0
        case arity = 1
        case owner = 2
    }

    func readCandidate(at index: UInt64, owner: SymbolID, name: InternedString, field: CandidateField) -> UInt64 {
        if field == .header, index == 0 {
            if let ownerSymbol = symbols.symbol(owner) {
                candidateIDs = symbols.lookupAll(fqName: ownerSymbol.fqName + [name])
            } else {
                candidateIDs = []
            }
        }
        guard index < candidateIDs.count else { return UInt64.max }
        let id = candidateIDs[Int(index)]
        switch field {
        case .header:
            guard let candidate = symbols.symbol(id), let shortName = candidate.fqName.last else { return 0 }
            let rawName = UInt64(UInt32(bitPattern: shortName.rawValue))
            let isFunction: UInt64 = candidate.kind == .function ? 1 : 0
            let isOperator: UInt64 = candidate.flags.contains(.operatorFunction) ? 2 : 0
            return (rawName << 2) | isFunction | isOperator
        case .arity:
            return symbols.functionSignature(for: id).map { UInt64($0.parameterTypes.count) } ?? UInt64.max
        case .owner:
            return symbols.parentSymbol(for: id).map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? UInt64.max
        }
    }
}

extension LeanParser {
    private typealias ReadOperatorParent = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt64) -> UInt64
    private typealias ReadOperatorCandidate = @convention(c) (
        UnsafeMutableRawPointer, UInt32, UInt32, UInt64, UInt8
    ) -> UInt64
    private typealias ObjectLiteralInheritsOperator = @convention(c) (
        UnsafeMutableRawPointer, ReadOperatorParent, ReadOperatorCandidate, UInt32, UInt32, UInt64
    ) -> UInt64

    private static let objectLiteralInheritsOperatorEntry = featureSymbol(
        "kswiftk_lean_parser_object_literal_inherits_operator", as: ObjectLiteralInheritsOperator.self
    )

    static func objectLiteralInheritsOperator(
        name: InternedString,
        parameterCount: Int,
        owner: SymbolID,
        symbols: SymbolTable
    ) -> Bool? {
        guard let entry = objectLiteralInheritsOperatorEntry else { return nil }
        let lookup = ObjectLiteralOperatorLookup(symbols: symbols)
        let result = withExtendedLifetime(lookup) {
            entry(
                Unmanaged.passUnretained(lookup).toOpaque(),
                { state, owner, index in
                    let lookup = Unmanaged<ObjectLiteralOperatorLookup>.fromOpaque(state).takeUnretainedValue()
                    return lookup.parent(at: index, of: SymbolID(rawValue: Int32(bitPattern: owner)))
                },
                { state, owner, name, index, field in
                    guard let field = ObjectLiteralOperatorLookup.CandidateField(rawValue: field) else {
                        return UInt64.max
                    }
                    let lookup = Unmanaged<ObjectLiteralOperatorLookup>.fromOpaque(state).takeUnretainedValue()
                    return lookup.readCandidate(
                        at: index,
                        owner: SymbolID(rawValue: Int32(bitPattern: owner)),
                        name: InternedString(rawValue: Int32(bitPattern: name)),
                        field: field
                    )
                },
                UInt32(bitPattern: owner.rawValue),
                UInt32(bitPattern: name.rawValue),
                UInt64(parameterCount)
            )
        }
        return result <= 1 ? result == 1 : nil
    }
}

struct ObjectLiteralOuterReceivers {
    var outerClasses: [SymbolID] = []
    var properties: Set<SymbolID> = []
    var mutableProperties: Set<SymbolID> = []
}

extension LeanParser {
    private typealias ReadOuterReceiverGraph = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> UInt64
    private typealias EmitOuterReceiverCapture = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> Void
    private typealias ComputeOuterReceivers = @convention(c) (
        UInt64, UInt64, UnsafeMutableRawPointer, ReadOuterReceiverGraph, EmitOuterReceiverCapture
    ) -> Int32

    private static let objectLiteralOuterReceiversEntry = featureSymbol(
        "kswiftk_lean_parser_object_literal_outer_receivers", as: ComputeOuterReceivers.self
    )

    private final class OuterReceiverGraph {
        enum Query: UInt8 {
            case facts = 0
            case parent = 1
            case loadSupertypes = 2
            case loadRegisteredChildren = 3
            case rowElement = 4
        }

        enum Capture: UInt8 {
            case outerClass = 0
            case immutableProperty = 1
            case mutableProperty = 2
        }

        let symbols: SymbolTable
        var row: [SymbolID] = []
        var result = ObjectLiteralOuterReceivers()

        init(symbols: SymbolTable) {
            self.symbols = symbols
        }

        func read(_ query: Query, value: UInt32) -> UInt64 {
            let symbol = SymbolID(rawValue: Int32(bitPattern: value))
            switch query {
            case .facts:
                guard let info = symbols.symbol(symbol) else { return 0 }
                var flags: UInt64 = 0
                if info.kind == .class { flags |= 1 }
                if info.flags.contains(.innerClass) { flags |= 2 }
                if info.kind == .property { flags |= 4 }
                if info.flags.contains(.mutable) { flags |= 8 }
                return flags
            case .parent:
                return Self.encode(symbols.parentSymbol(for: symbol))
            case .loadSupertypes:
                row = symbols.directSupertypes(for: symbol)
                return UInt64(row.count)
            case .loadRegisteredChildren:
                row = Array(symbols.registeredChildren(of: symbol))
                return UInt64(row.count)
            case .rowElement:
                return Self.encode(row[Int(value)])
            }
        }

        func emit(_ kind: Capture, symbol: SymbolID) {
            switch kind {
            case .outerClass:
                result.outerClasses.append(symbol)
            case .immutableProperty:
                result.properties.insert(symbol)
            case .mutableProperty:
                result.properties.insert(symbol)
                result.mutableProperties.insert(symbol)
            }
        }

        static func encode(_ symbol: SymbolID?) -> UInt64 {
            symbol.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max
        }
    }

    static func objectLiteralOuterReceivers(
        enclosing: SymbolID?, implicit: SymbolID?, symbols: SymbolTable
    ) -> ObjectLiteralOuterReceivers? {
        guard let compute = objectLiteralOuterReceiversEntry else { return nil }
        let graph = OuterReceiverGraph(symbols: symbols)
        let success = withExtendedLifetime(graph) {
            compute(
                OuterReceiverGraph.encode(enclosing), OuterReceiverGraph.encode(implicit),
                Unmanaged.passUnretained(graph).toOpaque(),
                { context, query, value in
                    let graph = Unmanaged<OuterReceiverGraph>.fromOpaque(context).takeUnretainedValue()
                    return graph.read(OuterReceiverGraph.Query(rawValue: query)!, value: value)
                },
                { context, kind, value in
                    let graph = Unmanaged<OuterReceiverGraph>.fromOpaque(context).takeUnretainedValue()
                    graph.emit(OuterReceiverGraph.Capture(rawValue: kind)!, symbol: SymbolID(rawValue: Int32(bitPattern: value)))
                }
            )
        }
        return success == 1 ? graph.result : nil
    }
}

// MARK: - NoArgSuperConstructor

enum NoArgSuperConstructorPlan: Equatable {
    case delegate(Int)
    case implicitEnumSuper
    case missingSuper
}

extension LeanParser {
    static func noArgSuperConstructor(
        candidates: [(arity: Int, defaultFlags: [Bool])],
        isEnum: Bool
    ) -> NoArgSuperConstructorPlan? {
        var rows: [UInt64] = []
        for candidate in candidates {
            rows.append(UInt64(candidate.arity))
            rows.append(UInt64(candidate.defaultFlags.count))
            rows.append(contentsOf: candidate.defaultFlags.lazy.map { $0 ? 1 : 0 })
        }
        let input = NoArgSuperConstructorInput(
            candidates: rows,
            candidateCount: UInt64(candidates.count),
            isEnum: isEnum
        )
        guard let result = runScan(input) else { return nil }
        switch result.kind {
        case 1 where result.index < UInt64(candidates.count):
            return .delegate(Int(result.index))
        case 2:
            return .implicitEnumSuper
        case 3:
            return .missingSuper
        default:
            return nil
        }
    }
}

// MARK: - ObjectSuperConstructor

extension LeanParser {
    static func objectSuperConstructor(
        argumentTypes: [TypeID?],
        candidateSignatures: [[TypeID?]?]
    ) -> Int? {
        // Zero represents an unknown argument or a type-parameter wildcard.
        // Each signature starts with its arity plus one, or zero if unavailable.
        func typeWord(_ type: TypeID?) -> UInt64 {
            type.map { UInt64(UInt32(bitPattern: $0.rawValue)) + 1 } ?? 0
        }

        var words = argumentTypes.map(typeWord)
        for signature in candidateSignatures {
            guard let signature else {
                words.append(0)
                continue
            }
            words.append(UInt64(signature.count) + 1)
            words.append(contentsOf: signature.lazy.map(typeWord))
        }
        let result = requireLeanResult(runScan(ObjectSuperConstructorInput(
            words: words,
            argumentCount: UInt64(argumentTypes.count)
        )))
        precondition(result.valid && result.candidatePlusOne <= UInt64(candidateSignatures.count))
        return result.candidatePlusOne == 0 ? nil : Int(result.candidatePlusOne - 1)
    }
}

// MARK: - SupertypeCompanionInit

extension LeanParser {
    private enum SupertypeKind: UInt64 {
        case other = 0
        case classLike = 1
        case interface = 2
    }

    static func supertypeCompanionInitOrder(
        for root: SymbolID,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        let symbols = sema.symbols
        let directSupertypes = symbols.directSupertypes(for: root)
        guard !directSupertypes.isEmpty else { return [] }

        var nodes = [root]
        var indices: [SymbolID: UInt64] = [root: 0]
        var companions: [SymbolID?] = []
        var words: [UInt64] = []
        var index = 0
        while index < nodes.count {
            let node = nodes[index]
            let kind: SupertypeKind
            switch symbols.symbol(node)?.kind {
            case .class, .enumClass: kind = .classLike
            case .interface: kind = .interface
            default: kind = .other
            }
            let abstractMembers: [UInt64] = kind == .interface ? symbols.children(of: node).compactMap { child in
                guard let member = symbols.symbol(child),
                      member.kind == .function || member.kind == .property
                else { return nil }
                return member.flags.contains(.abstractType) ? 1 : 0
            } : []
            let companion = symbols.companionObjectSymbolIfKnown(for: node)
                ?? symbols.companionBlockObjectSymbol(for: node, interner: interner)
            let supertypes = index == 0 ? directSupertypes : symbols.directSupertypes(for: node)

            companions.append(companion)
            words.append(contentsOf: [
                kind.rawValue, companion == nil ? 0 : 1, UInt64(abstractMembers.count), UInt64(supertypes.count),
            ])
            words.append(contentsOf: abstractMembers)
            for supertype in supertypes {
                if let known = indices[supertype] {
                    words.append(known)
                } else {
                    let position = UInt64(nodes.count)
                    indices[supertype] = position
                    nodes.append(supertype)
                    words.append(position)
                }
            }
            index += 1
        }

        let input = SupertypeCompanionInitInput(
            words: words,
            anyIndex: sema.types.anyClassSymbol.flatMap { indices[$0] } ?? .max,
            nodeCount: UInt64(nodes.count)
        )
        guard let result = runScan(input), result.valid == 1 else {
            preconditionFailure("Lean supertype companion initialization planning failed")
        }
        return result.order.map { position in
            guard position < UInt64(companions.count), let companion = companions[Int(position)] else {
                preconditionFailure("Lean returned an invalid supertype companion")
            }
            return companion
        }
    }
}

// MARK: - SyntheticCompanionInitialization

extension LeanParser {
    struct SyntheticCompanionPlanEntry: Equatable {
        let symbol: SymbolID
        let emitNominalType: Bool
    }

    private enum SyntheticCompanionOwnerKind: UInt64 {
        case ineligible = 0
        case classNominal = 1
        case interface = 2
        case enumClass = 3
    }

    private static func syntheticCompanionSymbolWord(_ symbol: SymbolID) -> UInt64 {
        UInt64(UInt32(bitPattern: symbol.rawValue))
    }

    static func referencedSyntheticCompanionPlan(
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner
    ) -> [SyntheticCompanionPlanEntry] {
        var rows: [[UInt64]] = []
        for expression in arena.expressions {
            guard case let .symbolRef(companionSymbol) = expression,
                  let companion = sema.symbols.symbol(companionSymbol)
            else { continue }

            var ownerKind = SyntheticCompanionOwnerKind.ineligible
            var ownerCompanionMatches = false
            if let ownerSymbol = sema.symbols.parentSymbolIfKnown(for: companionSymbol),
               let owner = sema.symbols.symbol(ownerSymbol) {
                switch owner.kind {
                case .class:
                    ownerKind = .classNominal
                case .interface:
                    ownerKind = .interface
                case .enumClass:
                    ownerKind = .enumClass
                default:
                    ownerKind = .ineligible
                }
                ownerCompanionMatches = sema.symbols.companionObjectSymbol(for: ownerSymbol) == companionSymbol
            }

            // Swift string ordering uses canonical composition. Transport the
            // normalized ordering key as one Unicode scalar per word so Lean
            // sorts the same sequence rather than a UTF-8-byte approximation.
            let orderingKey = companion.fqName.map(interner.resolve)
                .joined(separator: ".")
                .precomposedStringWithCanonicalMapping
                .unicodeScalars.map { UInt64($0.value) }
            rows.append([
                syntheticCompanionSymbolWord(companionSymbol),
                companion.kind == .object ? 1 : 0,
                companion.flags.contains(.synthetic) ? 1 : 0,
                companion.flags.contains(.expectDeclaration) ? 1 : 0,
                sema.symbols.externalLinkNameIfKnown(for: companionSymbol) == nil ? 0 : 1,
                ownerKind.rawValue,
                ownerCompanionMatches ? 1 : 0,
                UInt64(orderingKey.count),
            ] + orderingKey)
        }

        var existingGlobals: [UInt64] = []
        var existingNominals: [UInt64] = []
        for declaration in arena.declarations {
            switch declaration {
            case let .global(global):
                existingGlobals.append(syntheticCompanionSymbolWord(global.symbol))
            case let .nominalType(nominal):
                existingNominals.append(syntheticCompanionSymbolWord(nominal.symbol))
            case .function:
                break
            }
        }

        var words: [UInt64] = [UInt64(rows.count)]
        for row in rows {
            words.append(contentsOf: row)
        }
        words.append(UInt64(existingGlobals.count))
        words.append(contentsOf: existingGlobals)
        words.append(UInt64(existingNominals.count))
        words.append(contentsOf: existingNominals)

        guard let result = runScan(SyntheticCompanionInitializationInput(words: words)),
              result.valid == 1,
              result.plan.count % 2 == 0
        else {
            preconditionFailure("Lean synthetic companion initialization planning failed")
        }

        return stride(from: 0, to: result.plan.count, by: 2).map { index in
            let symbolWord = result.plan[index]
            let nominalWord = result.plan[index + 1]
            guard symbolWord <= UInt64(Int32.max), nominalWord <= 1,
                  let rawSymbol = Int32(exactly: symbolWord)
            else {
                preconditionFailure("Lean returned an invalid synthetic companion plan entry")
            }
            return SyntheticCompanionPlanEntry(
                symbol: SymbolID(rawValue: rawSymbol),
                emitNominalType: nominalWord == 1
            )
        }
    }
}
