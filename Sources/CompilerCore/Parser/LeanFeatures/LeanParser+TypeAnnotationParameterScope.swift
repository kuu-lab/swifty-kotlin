extension LeanParser {
    private typealias TypeAnnotationScopeQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt64) -> UInt64
    private typealias TypeAnnotationScopeEmit = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> Void
    private typealias TypeAnnotationScopeEntry = @convention(c) (
        UnsafeMutableRawPointer, TypeAnnotationScopeQuery, TypeAnnotationScopeEmit, UInt32
    ) -> UInt64

    private static let typeAnnotationScopeEntry = featureSymbol(
        "kswiftk_lean_parser_type_annotation_parameter_scope", as: TypeAnnotationScopeEntry.self
    )

    private enum TypeAnnotationScopeOperation: UInt8 {
        case owner = 0
        case parent = 1
        case nominalParameters = 2
        case aliasParameters = 3
        case signatureParameters = 4
        case parameter = 5
    }

    private final class TypeAnnotationScopeLookup {
        let symbols: SymbolTable
        let types: TypeSystem
        var parameters: [SymbolID] = []
        var bindings: [InternedString: SymbolID] = [:]

        init(symbols: SymbolTable, types: TypeSystem) {
            self.symbols = symbols
            self.types = types
        }

        func query(_ operation: TypeAnnotationScopeOperation, _ index: UInt64) -> UInt64 {
            let owner = SymbolID(rawValue: Int32(bitPattern: UInt32(truncatingIfNeeded: index)))
            switch operation {
            case .owner:
                symbols.ensureLazyImportedMetadataLoaded(for: owner)
                guard let symbol = symbols.symbol(owner) else { return 0 }
                let kind: UInt64 = switch symbol.kind {
                case .class, .interface, .object, .enumClass, .annotationClass: 1
                case .typeAlias: 2
                default: 0
                }
                let inner: UInt64 = symbol.flags.contains(.innerClass) ? 4 : 0
                let local: UInt64 = symbol.flags.contains(.localDeclSynthetic) ? 8 : 0
                return kind | inner | local
            case .parent:
                guard let parent = symbols.parentSymbol(for: owner) else { return .max }
                return UInt64(UInt32(bitPattern: parent.rawValue))
            case .nominalParameters:
                parameters = types.nominalTypeParameterSymbols(for: owner)
            case .aliasParameters:
                parameters = symbols.typeAliasTypeParameters(for: owner)
            case .signatureParameters:
                parameters = symbols.functionSignature(for: owner)?.typeParameterSymbols ?? []
            case .parameter:
                guard let index = Int(exactly: index), parameters.indices.contains(index) else { return .max }
                let parameter = parameters[index]
                guard let name = symbols.name(of: parameter) else { return .max }
                return (UInt64(UInt32(bitPattern: name.rawValue)) << 32)
                    | UInt64(UInt32(bitPattern: parameter.rawValue))
            }
            return UInt64(parameters.count)
        }
    }

    static func typeAnnotationParameters(
        for owner: SymbolID, symbols: SymbolTable, types: TypeSystem
    ) -> [InternedString: SymbolID]? {
        guard let entry = typeAnnotationScopeEntry else { return nil }
        let lookup = TypeAnnotationScopeLookup(symbols: symbols, types: types)
        let status = withExtendedLifetime(lookup) {
            entry(
                Unmanaged.passUnretained(lookup).toOpaque(),
                { state, operation, index in
                    guard let operation = TypeAnnotationScopeOperation(rawValue: operation) else { return .max }
                    return Unmanaged<TypeAnnotationScopeLookup>.fromOpaque(state)
                        .takeUnretainedValue().query(operation, index)
                },
                { state, name, symbol in
                    let lookup = Unmanaged<TypeAnnotationScopeLookup>.fromOpaque(state).takeUnretainedValue()
                    lookup.bindings[InternedString(rawValue: Int32(bitPattern: name))] =
                        SymbolID(rawValue: Int32(bitPattern: symbol))
                },
                UInt32(bitPattern: owner.rawValue)
            )
        }
        return status == 0 ? lookup.bindings : nil
    }
}
