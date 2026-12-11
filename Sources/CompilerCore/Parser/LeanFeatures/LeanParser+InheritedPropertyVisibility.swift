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
