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
