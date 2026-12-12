import Foundation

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
