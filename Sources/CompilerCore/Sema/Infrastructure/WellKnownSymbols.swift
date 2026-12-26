enum WellKnownCollectionFactory: String, CaseIterable, Hashable, Sendable {
    case emptyList
    case listOf
    case mutableListOf
    case arrayListOf
    case emptySet
    case setOf
    case setOfNotNull
    case mutableSetOf
    case hashSetOf
    case linkedSetOf
    case emptyMap
    case mapOf
    case mutableMapOf
    case hashMapOf
    case linkedMapOf

    var simpleName: String {
        rawValue
    }
}

enum WellKnownEnumIntrinsic: String, CaseIterable, Hashable, Sendable {
    case enumValues
    case enumValueOf
    case enumEntries
    case enumEntriesIntrinsic

    var fqNameParts: [String] {
        switch self {
        case .enumValues, .enumValueOf:
            ["kotlin", simpleName]
        case .enumEntries, .enumEntriesIntrinsic:
            ["kotlin", "enums", simpleName]
        }
    }

    private var simpleName: String {
        rawValue
    }
}

enum WellKnownReflectIntrinsic: CaseIterable, Hashable, Sendable {
    case typeOf

    var fqNameParts: [String] {
        switch self {
        case .typeOf:
            ["kotlin", "reflect", "typeOf"]
        }
    }
}

private enum WellKnownSymbol: Hashable, Sendable {
    case collectionFactory(WellKnownCollectionFactory)
    case enumIntrinsic(WellKnownEnumIntrinsic)
    case reflectIntrinsic(WellKnownReflectIntrinsic)
    case contractIntrinsic

    static var all: [WellKnownSymbol] {
        WellKnownCollectionFactory.allCases.map { .collectionFactory($0) }
            + WellKnownEnumIntrinsic.allCases.map { .enumIntrinsic($0) }
            + WellKnownReflectIntrinsic.allCases.map { .reflectIntrinsic($0) }
            + [.contractIntrinsic]
    }

    var fqNameParts: [String] {
        switch self {
        case let .collectionFactory(factory):
            ["kotlin", "collections", factory.simpleName]
        case let .enumIntrinsic(intrinsic):
            intrinsic.fqNameParts
        case let .reflectIntrinsic(intrinsic):
            intrinsic.fqNameParts
        case .contractIntrinsic:
            ["kotlin", "contracts", "contract"]
        }
    }
}

struct WellKnownSymbols: Sendable {
    static let empty = WellKnownSymbols(symbolByID: [:])

    private let symbolByID: [SymbolID: WellKnownSymbol]

    private init(symbolByID: [SymbolID: WellKnownSymbol]) {
        self.symbolByID = symbolByID
    }

    init(symbols: SymbolTable, interner: StringInterner, sourceManager: SourceManager) {
        var symbolByID: [SymbolID: WellKnownSymbol] = [:]
        for knownSymbol in WellKnownSymbol.all {
            let fqName = knownSymbol.fqNameParts.map(interner.intern)
            for symbolID in symbols.lookupAll(fqName: fqName) {
                guard let symbol = symbols.symbol(symbolID),
                      symbol.kind == .function,
                      Self.isCompilerOwned(symbol, symbols: symbols, sourceManager: sourceManager)
                else {
                    continue
                }
                symbolByID[symbolID] = knownSymbol
            }
        }
        self.init(symbolByID: symbolByID)
    }

    private static func isCompilerOwned(
        _ symbol: SemanticSymbol,
        symbols: SymbolTable,
        sourceManager: SourceManager
    ) -> Bool {
        if symbol.flags.contains(.synthetic) || symbol.flags.contains(.importedLibrary) {
            return true
        }
        let fileID = symbols.sourceFileID(for: symbol.id) ?? symbol.declSite?.start.file
        return fileID.flatMap { sourceManager.origin(of: $0)?.isBundledStdlib } == true
    }

    func collectionFactory(for symbol: SymbolID?) -> WellKnownCollectionFactory? {
        guard let symbol,
              case let .collectionFactory(factory) = symbolByID[symbol]
        else {
            return nil
        }
        return factory
    }

    func enumIntrinsic(for symbol: SymbolID?) -> WellKnownEnumIntrinsic? {
        guard let symbol,
              case let .enumIntrinsic(intrinsic) = symbolByID[symbol]
        else {
            return nil
        }
        return intrinsic
    }

    func reflectIntrinsic(for symbol: SymbolID?) -> WellKnownReflectIntrinsic? {
        guard let symbol,
              case let .reflectIntrinsic(intrinsic) = symbolByID[symbol]
        else {
            return nil
        }
        return intrinsic
    }

    func isContractIntrinsic(for symbol: SymbolID?) -> Bool {
        guard let symbol,
              case .contractIntrinsic = symbolByID[symbol]
        else {
            return false
        }
        return true
    }
}
