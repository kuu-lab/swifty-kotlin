struct KIRInterfacePropertyLayout {
    var getters: [KIRInterfacePropertyGetterSlot] = []
    var setters: [KIRInterfacePropertySetterSlot] = []
}

func kirInterfacePropertyLayout(
    interfaceSymbol: SymbolID,
    sema: SemaModule,
    interner: StringInterner
) -> KIRInterfacePropertyLayout {
    let symbols = sema.symbols
    guard let interface = symbols.symbol(interfaceSymbol), interface.kind == .interface,
          let layout = symbols.nominalLayout(for: interfaceSymbol)
    else {
        return KIRInterfacePropertyLayout()
    }

    let candidates = symbols.declaredChildren(of: interfaceSymbol)
        .compactMap { symbols.symbol($0) }
        .filter { $0.kind == .property }
    let names = KnownCompilerNames(interner: interner)
    let owner: InterfacePropertyOwner = switch interface.fqName {
    case names.kotlinCollectionsCollectionFQName: .collection
    case names.kotlinCollectionsMapFQName: .map
    case names.kotlinRangesClosedFloatingPointRangeFQName: .closedFloatingPointRange
    case ["kotlin", "coroutines", "Continuation"].map(interner.intern): .continuation
    case ["kotlinx", "coroutines", "channels", "SendChannel"].map(interner.intern): .sendChannel
    default: .other
    }

    // Swift String comparison accounts for Unicode canonical equivalence in the itable ABI.
    let resolvedNames = Dictionary(uniqueKeysWithValues:
        Set(candidates.map(\.name) + [names.size]).map { ($0, interner.resolve($0)) })
    let nameRanks = Dictionary(uniqueKeysWithValues:
        Set(resolvedNames.values).sorted().enumerated().map { ($1, UInt64($0)) })
    let nameTags = Dictionary(uniqueKeysWithValues:
        ["size", "entries", "keys", "values", "start", "endInclusive", "context", "isClosedForSend"]
            .enumerated().map { (interner.intern($1), UInt64($0 + 1)) })
    let sizeRank = nameRanks[resolvedNames[names.size]!]!
    var words = [owner.rawValue, UInt64(layout.vtableSize), sizeRank]
    words.reserveCapacity(words.count + 4 * candidates.count)
    for property in candidates {
        let runtimeLinked = symbols.externalLinkName(for: property.id)?.isEmpty == false
            || symbols.annotations(for: property.id).contains {
                KnownCompilerAnnotation.ksSymbolName.matches($0.annotationFQName)
            }
        let isDeclared = property.declSite != nil || property.flags.contains(.importedLibrary)
        let flags: UInt64 = (property.visibility == .private ? 1 : 0)
            | (isDeclared ? 2 : 0)
            | (runtimeLinked ? 4 : 0)
            | (property.flags.contains(.mutable) ? 8 : 0)
        words.append(nameTags[property.name, default: 0])
        words.append(nameRanks[resolvedNames[property.name]!]!)
        words.append(UInt64(property.id.rawValue) + 1)
        words.append(flags)
    }

    guard let plan = LeanParser.runScan(
        InterfacePropertySlotsScanInput(values: words)
    ), plan.words.count % 3 == 0 else {
        preconditionFailure("Lean interface property slot planning did not return a valid result")
    }

    var result = KIRInterfacePropertyLayout()
    result.getters.reserveCapacity(plan.words.count / 3)
    for index in stride(from: 0, to: plan.words.count, by: 3) {
        let candidateIndex = Int(plan.words[index])
        let property = candidateIndex == candidates.count ? nil : candidates[candidateIndex]
        let name = property?.name ?? names.size
        result.getters.append(KIRInterfacePropertyGetterSlot(
            propertySymbol: property?.id, propertyName: name, slot: Int(plan.words[index + 1])
        ))
        if let property, plan.words[index + 2] != 0 {
            result.setters.append(KIRInterfacePropertySetterSlot(
                propertySymbol: property.id, propertyName: name, slot: Int(plan.words[index + 2] - 1)
            ))
        }
    }
    return result
}

private enum InterfacePropertyOwner: UInt64 {
    case other
    case collection
    case map
    case closedFloatingPointRange
    case continuation
    case sendChannel
}
