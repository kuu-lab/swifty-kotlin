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
