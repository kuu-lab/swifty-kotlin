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
