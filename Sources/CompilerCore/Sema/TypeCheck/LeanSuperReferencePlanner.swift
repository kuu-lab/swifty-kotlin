enum LeanSuperReferencePlanner {
    enum Resolution {
        case noSuperclass
        case noQualifiedSupertype(InternedString)
        case enumEntrySuper(TypeID)
        case implicitReceiver
        case receiver
        case direct(owner: SymbolID, supertype: SymbolID)
    }

    static func resolve(
        receiver: SymbolID?,
        qualifier: InternedString?,
        isLabeled: Bool,
        ctx: TypeInferenceContext
    ) -> Resolution {
        let symbols = ctx.sema.symbols
        let supertypes = receiver.map { symbols.directSupertypes(for: $0) } ?? []
        let receiverSymbol = receiver.flatMap(ctx.cachedSymbol)
        let declarationParent = ctx.currentDeclSymbol.flatMap { symbols.parentSymbol(for: $0) }
        let candidates = supertypes.map { id in
            let symbol = ctx.cachedSymbol(id)
            return (word(symbol?.name.rawValue) << 3) | kindWord(symbol?.kind)
        }
        let result = requireLeanResult(LeanParser.runScan(SuperReferenceInput(
            candidates: candidates,
            qualifier: optionalWord(qualifier?.rawValue),
            isLabeled: isLabeled,
            receiver: optionalWord(receiver?.rawValue),
            receiverName: optionalWord(receiverSymbol?.name.rawValue),
            receiverKind: symbolKind(receiverSymbol?.kind),
            enclosingClass: optionalWord(ctx.enclosingClassSymbol?.rawValue),
            enumEntrySuperOwner: optionalWord(ctx.enumEntrySuperContext?.ownerSymbol.rawValue),
            declarationParentKind: symbolKind(declarationParent.flatMap { symbols.symbol($0)?.kind }),
            declarationGrandparent: optionalWord(declarationParent.flatMap { symbols.parentSymbol(for: $0) }?.rawValue)
        )))
        switch result.tag {
        case 0: return .noSuperclass
        case 1: return .noQualifiedSupertype(requireLeanResult(qualifier))
        case 2: return .enumEntrySuper(requireLeanResult(ctx.enumEntrySuperContext?.type))
        case 3: return .implicitReceiver
        case 4: return .receiver
        case 5 where result.index < UInt64(supertypes.count):
            return .direct(owner: requireLeanResult(receiver), supertype: supertypes[Int(result.index)])
        default:
            preconditionFailure("Invalid Lean super reference resolution.")
        }
    }

    private static func optionalWord(_ rawValue: Int32?) -> UInt64? {
        rawValue.map { UInt64(UInt32(bitPattern: $0)) }
    }

    private static func word(_ rawValue: Int32?) -> UInt64 {
        rawValue.map { UInt64(UInt32(bitPattern: $0)) } ?? UInt64.max
    }

    private static func symbolKind(_ kind: SymbolKind?) -> LeanBindings.SuperReference.SymbolKind {
        switch kind {
        case .class: .classType
        case .interface: .interface
        case .enumClass: .enumClass
        case .field: .field
        default: .other
        }
    }

    private static func kindWord(_ kind: SymbolKind?) -> UInt64 {
        switch kind {
        case .class: 1
        case .interface: 2
        case .enumClass: 3
        case .field: 4
        default: 0
        }
    }
}
