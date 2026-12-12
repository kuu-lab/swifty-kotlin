import Foundation

enum LeanMemberCallBindingPlanner {
    private struct ExtensionCandidate {
        let symbol: SymbolID
        let receiverFlags: UInt64
    }

    private final class Oracle {
        let sema: SemaModule
        let calleeName: InternedString
        let argumentTypes: [TypeID]
        let ownerTypeArguments: [TypeArg]
        let extensionCandidates: [ExtensionCandidate]

        private var supertypesByOwner: [SymbolID: [SymbolID]] = [:]
        private var membersByOwner: [SymbolID: [SymbolID]] = [:]

        init(
            sema: SemaModule,
            calleeName: InternedString,
            argumentTypes: [TypeID],
            ownerTypeArguments: [TypeArg],
            extensionCandidates: [ExtensionCandidate]
        ) {
            self.sema = sema
            self.calleeName = calleeName
            self.argumentTypes = argumentTypes
            self.ownerTypeArguments = ownerTypeArguments
            self.extensionCandidates = extensionCandidates
        }

        func query(kind: UInt8, left: UInt64, right: UInt64) -> UInt64 {
            switch kind {
            case 1:
                guard let owner = decodeSymbolID(left) else { return UInt64.max }
                return UInt64(supertypes(of: owner).count)
            case 2:
                guard let owner = decodeSymbolID(left),
                      let index = Int(exactly: right),
                      supertypes(of: owner).indices.contains(index),
                      let value = encodeSymbolID(supertypes(of: owner)[index])
                else { return UInt64.max }
                return value
            case 3:
                guard let owner = decodeSymbolID(left) else { return UInt64.max }
                return UInt64(members(of: owner).count)
            case 4:
                guard let owner = decodeSymbolID(left),
                      let index = Int(exactly: right),
                      members(of: owner).indices.contains(index),
                      let value = encodeSymbolID(members(of: owner)[index])
                else { return UInt64.max }
                return value
            case 5:
                guard let symbol = decodeSymbolID(left),
                      let declaration = sema.symbols.symbol(symbol)
                else { return UInt64.max }
                return declaration.declSite == nil ? 1 : 0
            case 6:
                return UInt64(extensionCandidates.count)
            case 7:
                guard let index = Int(exactly: left),
                      extensionCandidates.indices.contains(index),
                      let value = encodeSymbolID(extensionCandidates[index].symbol)
                else { return UInt64.max }
                return value
            case 8:
                guard let index = Int(exactly: left), extensionCandidates.indices.contains(index) else {
                    return UInt64.max
                }
                return extensionCandidates[index].receiverFlags
            case 9:
                guard let symbol = decodeSymbolID(left) else { return 0 }
                return isCompatible(symbol) ? 1 : 0
            default:
                return UInt64.max
            }
        }

        private func supertypes(of owner: SymbolID) -> [SymbolID] {
            if let cached = supertypesByOwner[owner] { return cached }
            let result = sema.symbols.directSupertypes(for: owner).filter { $0.rawValue >= 0 }
            supertypesByOwner[owner] = result
            return result
        }

        private func members(of owner: SymbolID) -> [SymbolID] {
            if let cached = membersByOwner[owner] { return cached }
            guard let ownerSymbol = sema.symbols.symbol(owner) else { return [] }
            let result = sema.symbols.lookupAll(fqName: ownerSymbol.fqName + [calleeName]).filter { symbol in
                sema.symbols.symbol(symbol)?.kind == .function
            }
            membersByOwner[owner] = result
            return result
        }

        private func isCompatible(_ candidate: SymbolID) -> Bool {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == argumentTypes.count
            else {
                return false
            }
            let owner = sema.symbols.parentSymbol(for: candidate)
            return zip(argumentTypes, signature.parameterTypes).allSatisfy { argumentType, parameterType in
                let effectiveParameterType = owner.map {
                    sema.types.substituteNominalTypeParameters(
                        in: parameterType, owner: $0, ownerArgs: ownerTypeArguments
                    )
                } ?? parameterType
                return sema.types.isSubtype(argumentType, effectiveParameterType)
            }
        }
    }

    static func select(
        rootOwner: SymbolID,
        nullableReceiver: Bool,
        nonNullReceiverType: TypeID,
        argumentTypes: [TypeID],
        calleeName: InternedString,
        sema: SemaModule,
        interner: StringInterner,
        ownerTypeArguments: [TypeArg]
    ) -> SymbolID? {
        guard let root = encodeSymbolID(rootOwner),
              let ownerLimit = UInt64(exactly: sema.symbols.count),
              let argumentCount = UInt64(exactly: argumentTypes.count)
        else {
            return nil
        }
        let isNullOrEmptyCall = interner.resolve(calleeName) == "isNullOrEmpty"
        let extensionCandidates = nullableReceiver
            ? extensionCandidates(
                named: calleeName,
                nonNullReceiverType: nonNullReceiverType,
                argumentCount: argumentTypes.count,
                sema: sema
            )
            : []
        let oracle = Oracle(
            sema: sema,
            calleeName: calleeName,
            argumentTypes: argumentTypes,
            ownerTypeArguments: ownerTypeArguments,
            extensionCandidates: extensionCandidates
        )
        let selected = withExtendedLifetime(oracle) {
            LeanParser.memberCallBinding(
                root: root,
                ownerLimit: ownerLimit,
                nullableReceiver: nullableReceiver,
                nameIsNullOrEmpty: isNullOrEmptyCall,
                argumentCount: argumentCount,
                context: Unmanaged.passUnretained(oracle).toOpaque(),
                query: { context, kind, left, right in
                    Unmanaged<Oracle>.fromOpaque(context).takeUnretainedValue()
                        .query(kind: kind, left: left, right: right)
                }
            )
        }
        return decodeSymbolID(selected)
    }

    private static func extensionCandidates(
        named calleeName: InternedString,
        nonNullReceiverType: TypeID,
        argumentCount: Int,
        sema: SemaModule
    ) -> [ExtensionCandidate] {
        let actualClassType = resolveClassType(nonNullReceiverType, sema: sema)
        return sema.symbols.lookupByShortName(calleeName).compactMap { candidate in
            guard let symbol = sema.symbols.symbol(candidate) else { return nil }
            let extensionSymbol: SymbolID
            switch symbol.kind {
            case .function:
                extensionSymbol = candidate
            case .property:
                guard argumentCount == 0,
                      let getter = sema.symbols.extensionPropertyGetterAccessor(for: candidate)
                else {
                    return nil
                }
                extensionSymbol = getter
            default:
                return nil
            }
            guard let signature = sema.symbols.functionSignature(for: extensionSymbol),
                  let declaredReceiver = signature.receiverType
            else {
                return nil
            }
            let declaredNonNullReceiver = sema.types.makeNonNullable(declaredReceiver)
            var flags: UInt64 = 0
            if signature.parameterTypes.count == argumentCount { flags |= 1 }
            if sema.types.isSubtype(nonNullReceiverType, declaredNonNullReceiver) { flags |= 2 }
            if let actualClassType,
               let declaredClassType = resolveClassType(declaredNonNullReceiver, sema: sema)
            {
                let actualSymbol = actualClassType.classSymbol
                let declaredSymbol = declaredClassType.classSymbol
                if actualSymbol == declaredSymbol
                    || sema.types.isNominalSubtypeSymbol(actualSymbol, of: declaredSymbol)
                {
                    flags |= 4
                }
            }
            return ExtensionCandidate(symbol: extensionSymbol, receiverFlags: flags)
        }
    }

    private static func encodeSymbolID(_ symbol: SymbolID) -> UInt64? {
        UInt64(Int64(symbol.rawValue) - Int64(Int32.min))
    }

    private static func decodeSymbolID(_ rawValue: UInt64) -> SymbolID? {
        guard rawValue <= UInt64(UInt32.max),
              let value = Int32(exactly: Int64(rawValue) + Int64(Int32.min))
        else {
            return nil
        }
        return SymbolID(rawValue: value)
    }
}
