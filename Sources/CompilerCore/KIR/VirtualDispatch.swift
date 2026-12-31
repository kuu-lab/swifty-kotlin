import RuntimeABI

private typealias VirtualDispatchOwnerKind = LeanBindings.VirtualDispatch.OwnerKind
private typealias VirtualDispatchInterfaceReceiver = LeanBindings.VirtualDispatch.InterfaceReceiver

private func virtualDispatchOwnerKind(_ symbol: SemanticSymbol) -> VirtualDispatchOwnerKind {
    switch symbol.kind {
    case .class: .nominalClass
    case .interface: .interface
    case .property: .property
    default: .other
    }
}

private enum VirtualDispatchInterfaceLayout: UInt8 {
    case unqueried, missing, available
}

/// A nominal spelling is not a runtime representation contract. Require
/// actual user/project provenance for the selected declaration and owner,
/// and for a receiver inheriting that owner through the ordinary type graph.
func isUserOwnedNominalVirtualMember(
    callee: SymbolID?,
    receiverType: TypeID?,
    sema: SemaModule,
    sourceManager: SourceManager?
) -> Bool {
    let symbols = sema.symbols
    guard let callee, let member = symbols.symbol(callee), member.kind == .function,
          let ownerID = symbols.parentSymbol(for: callee),
          let owner = symbols.symbol(ownerID), owner.kind == .interface || owner.kind == .class,
          let receiverType,
          case let .classType(receiver) = sema.types.kind(of: sema.types.makeNonNullable(receiverType)),
          !symbols.isSyntheticStubSymbol(callee),
          !symbols.isSyntheticStubSymbol(ownerID),
          CallLowerer.isSourceBackedLinkName(symbols.externalLinkName(for: callee))
    else { return false }

    func isUserDeclaration(_ symbol: SemanticSymbol) -> Bool {
        if symbol.flags.contains(.importedLibrary) {
            return !symbols.isImportedStdlibSymbol(symbol.id)
        }
        guard let declSite = symbol.declSite, let sourceManager else { return false }
        return sourceManager.origin(of: symbols.sourceFileID(for: symbol.id) ?? declSite.start.file) == .user
    }

    // Preserve the direct owner's source/project provenance contract. For
    // inherited members also require a real user/project receiver, not just
    // a range spelling or a readable generic upper bound.
    guard owner.flags.contains(.importedLibrary) == member.flags.contains(.importedLibrary),
          isUserDeclaration(owner), isUserDeclaration(member)
    else { return false }
    if receiver.classSymbol == ownerID { return true }
    guard sema.types.isNominalSubtypeSymbol(receiver.classSymbol, of: ownerID),
          let receiverSymbol = symbols.symbol(receiver.classSymbol),
          receiverSymbol.kind == .class || receiverSymbol.kind == .interface,
          !symbols.isSyntheticStubSymbol(receiver.classSymbol)
    else { return false }
    return isUserDeclaration(receiverSymbol)
}

func resolveVirtualDispatchKind(
    callee: SymbolID,
    receiverTypeID: TypeID?,
    sema: SemaModule,
    interner: StringInterner,
    sourceManager: SourceManager? = nil
) -> KIRDispatchKind? {
    guard let member = sema.symbols.symbol(callee), member.kind == .function else { return nil }

    let privateMember = member.visibility == .private
    let unownedExtension = !privateMember
        && TypeCheckHelpers().declaresExtensionReceiver(callee, sema: sema, interner: interner)
        && sema.symbols.memberExtensionOwnerSymbol(for: callee) == nil
    // Runtime range boxes provide no Kotlin dispatch tables.
    let rangeReceiverCandidate = !privateMember && !unownedExtension && receiverTypeID.map {
        MemberRuntimeDispatch.rangeReceiverKind(for: $0, sema: sema, interner: interner) != nil
    } == true
    guard let ownerID = sema.symbols.parentSymbol(for: callee),
          let owner = sema.symbols.symbol(ownerID)
    else { return nil }
    // An inherited runtime ABI method on a final opaque factory handle has
    // no Kotlin object vtable. Keep this decision in the shared resolver so
    // ordinary/safe calls, callable references and imported bodies agree.
    if let receiverTypeID,
       case let .classType(receiver) = sema.types.kind(of: sema.types.makeNonNullable(receiverTypeID)),
       ownerID != receiver.classSymbol,
       let link = sema.symbols.externalLinkName(for: callee),
       RuntimeABISpec.byName[link] != nil,
       CallLowerer.isFinalRuntimeFactoryHandleNominal(receiver.classSymbol, sema: sema, interner: interner)
    {
        return nil
    }
    let ownerKind = virtualDispatchOwnerKind(owner)
    let rangeOwnerCandidate = ownerKind == .nominalClass
        && !privateMember && !unownedExtension && !rangeReceiverCandidate
        && isRuntimeRangeBoxOwner(owner, interner: interner)
    let ordinaryUserRangeMember = (rangeReceiverCandidate || rangeOwnerCandidate)
        && isUserOwnedNominalVirtualMember(
            callee: callee, receiverType: receiverTypeID,
            sema: sema, sourceManager: sourceManager
        )
    let rangeReceiver = rangeReceiverCandidate && !ordinaryUserRangeMember
    let rangeOwner = rangeOwnerCandidate && !ordinaryUserRangeMember

    let jobCompletion = !privateMember && !unownedExtension && !rangeReceiver && !rangeOwner
        && member.name == interner.intern("invokeOnCompletion")
        && owner.fqName == ["kotlinx", "coroutines", "Job"].map(interner.intern)
    let opaqueCoroutineReceiver = jobCompletion
        && mayBeOpaqueCoroutineReceiver(receiverTypeID, sema: sema, interner: interner)

    switch LeanParser.virtualDispatchOwner(VirtualDispatchOwnerInput(
        ownerKind: ownerKind,
        memberExtensionProperty: owner.flags.contains(.memberExtension),
        unownedExtension: unownedExtension,
        privateMember: privateMember,
        rangeReceiver: rangeReceiver,
        rangeOwner: rangeOwner,
        jobCompletion: jobCompletion,
        opaqueCoroutineReceiver: opaqueCoroutineReceiver
    )) {
    case .direct:
        return nil
    case .itable:
        guard let receiverTypeID,
              let methodSlot = sema.symbols.nominalLayout(for: ownerID)?.vtableSlots[callee]
        else { return nil }
        return resolveItableDispatchKind(
            ownerID: ownerID, methodSlot: methodSlot, receiverTypeID: receiverTypeID,
            abstractMember: member.flags.contains(.abstractType), sema: sema, interner: interner
        )
    case .vtable:
        guard let slot = sema.symbols.nominalLayout(for: ownerID)?.vtableSlots[callee],
              usesVtable(owner: owner, member: member, sema: sema)
        else { return nil }
        return .vtable(slot: slot)
    case .extensionAccessor:
        guard let classID = sema.symbols.parentSymbol(for: ownerID),
              let ownerClass = sema.symbols.symbol(classID), ownerClass.kind == .class,
              usesVtable(owner: ownerClass, member: nil, sema: sema),
              let layout = sema.symbols.nominalLayout(for: classID)
        else { return nil }
        let kind: PropertyAccessorKind = sema.symbols.extensionPropertySetterAccessor(for: ownerID) == callee
            ? .setter : .getter
        let slotSymbol = SyntheticSymbolScheme.propertyAccessorSymbol(for: ownerID, kind: kind)
        return layout.vtableSlots[slotSymbol].map { .vtable(slot: $0) }
    }
}

private func mayBeOpaqueCoroutineReceiver(
    _ receiverTypeID: TypeID?, sema: SemaModule, interner: StringInterner
) -> Bool {
    guard let receiverTypeID,
          case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(receiverTypeID)),
          let receiver = sema.symbols.symbol(classType.classSymbol)
    else { return true }
    return receiver.fqName.starts(with: ["kotlinx", "coroutines"].map(interner.intern))
}

private func isRuntimeRangeBoxOwner(_ owner: SemanticSymbol, interner: StringInterner) -> Bool {
    if MemberRuntimeDispatch.rangeReceiverKind(forClassSymbol: owner, interner: interner) != nil {
        return true
    }
    let fqName = owner.fqName
    guard fqName.count == 3,
          fqName[0] == interner.intern("kotlin"),
          fqName[1] == interner.intern("ranges")
    else { return false }
    return MemberRuntimeDispatch.rangeReceiverKind(forName: fqName[2], interner: interner) != nil
}

private func usesVtable(owner: SemanticSymbol, member: SemanticSymbol?, sema: SemaModule) -> Bool {
    let runtimeLinkName = member.flatMap { sema.symbols.externalLinkName(for: $0.id) }
    // Any's universal members use the runtime override registry. Unrelated class
    // layouts can number their own methods from slot zero, so Any's slots are not stable.
    let anyRuntimeBridge = switch runtimeLinkName {
    case "kk_any_member_to_string", "kk_any_member_hashCode", "kk_any_member_equals": true
    default: false
    }

    let ownerAbstract = owner.flags.contains(.abstractType)
    let ownerOpen = member != nil && owner.flags.contains(.openType)
    let hasSubtypes = !anyRuntimeBridge && !ownerAbstract && !ownerOpen
        && sema.symbols.hasDirectSubtypes(of: owner.id)
    let virtualMemberFlag = member?.flags.intersection([.openType, .abstractType, .overrideMember]).isEmpty == false

    return LeanParser.virtualDispatchUsesVtable(VirtualDispatchVtableInput(
        extensionAccessor: member == nil,
        anyRuntimeBridge: anyRuntimeBridge,
        internalMember: member?.visibility == .internal,
        finalMember: member?.flags.contains(.finalMember) == true,
        virtualMemberFlag: virtualMemberFlag,
        ownerHasSubtypes: hasSubtypes,
        ownerAbstract: ownerAbstract,
        ownerOpen: ownerOpen
    ))
}

private func resolveItableDispatchKind(
    ownerID: SymbolID,
    methodSlot: Int,
    receiverTypeID: TypeID,
    abstractMember: Bool,
    sema: SemaModule,
    interner: StringInterner
) -> KIRDispatchKind? {
    let receiverType = sema.types.makeNonNullable(receiverTypeID)
    var receiverKind: VirtualDispatchInterfaceReceiver = .unsupported
    var receiverClass: SemanticSymbol?
    switch sema.types.kind(of: receiverType) {
    case let .classType(classType):
        if let receiver = sema.symbols.symbol(classType.classSymbol) {
            switch receiver.kind {
            case .class:
                receiverKind = .nominalClass
                receiverClass = receiver
            case .interface:
                receiverKind = .interfaceOrTypeParam
            default:
                break
            }
        }
    case .typeParam:
        receiverKind = .interfaceOrTypeParam
    case .intersection:
        if containsNominalSubtype(receiverType, of: ownerID, sema: sema) {
            receiverKind = .matchingIntersection
        }
    default:
        break
    }

    let hasSubtypes = receiverClass.map { sema.symbols.hasDirectSubtypes(of: $0.id) } == true
    func plan(
        _ layout: VirtualDispatchInterfaceLayout,
        synthetic: Bool = false,
        interfaceSlot: Int? = nil
    ) -> LeanParser.VirtualDispatchItableRoute {
        LeanParser.virtualDispatchItable(VirtualDispatchItableInput(
            receiverKind: receiverKind,
            layoutStatus: layout.rawValue,
            hasSubtypes: hasSubtypes,
            abstractMember: abstractMember,
            synthetic: synthetic,
            hasInterfaceSlot: interfaceSlot != nil
        ))
    }

    var route = plan(.unqueried)
    var interfaceSlot: Int?
    if route == .receiverLayout {
        let receiver = requireLeanResult(receiverClass)
        if let layout = sema.symbols.nominalLayout(for: receiver.id) {
            // Synthetic stream classes have runtime-registered interface slots.
            let synthetic = receiver.flags.contains(.synthetic)
            interfaceSlot = synthetic ? nil : layout.itableSlots[ownerID]
            route = plan(.available, synthetic: synthetic, interfaceSlot: interfaceSlot)
        } else {
            route = plan(.missing)
        }
    }
    switch route {
    case .direct:
        return nil
    case .registeredSlot:
        return .itable(interfaceSlot: requireLeanResult(interfaceSlot), methodSlot: methodSlot)
    case .zeroSlot:
        return .itable(interfaceSlot: 0, methodSlot: methodSlot)
    case .dynamic:
        let interfaceTypeID = RuntimeTypeCheckToken.stableNominalTypeID(symbol: ownerID, sema: sema, interner: interner)
        return .itableDynamic(interfaceTypeID: interfaceTypeID, methodSlot: methodSlot)
    case .receiverLayout:
        preconditionFailure("Lean requested a receiver layout after it was queried")
    }
}

private func containsNominalSubtype(
    _ type: TypeID,
    of owner: SymbolID,
    sema: SemaModule,
    visitedTypeParameters: Set<SymbolID> = []
) -> Bool {
    switch sema.types.kind(of: sema.types.makeNonNullable(type)) {
    case let .classType(classType):
        return sema.types.isNominalSubtypeSymbol(classType.classSymbol, of: owner)
    case let .intersection(parts):
        return parts.contains {
            containsNominalSubtype($0, of: owner, sema: sema, visitedTypeParameters: visitedTypeParameters)
        }
    case let .typeParam(typeParameter):
        if let capture = typeParameter.capture {
            return containsNominalSubtype(capture.upper, of: owner, sema: sema, visitedTypeParameters: visitedTypeParameters)
        }
        guard !visitedTypeParameters.contains(typeParameter.symbol) else { return false }
        let visited = visitedTypeParameters.union([typeParameter.symbol])
        return sema.symbols.typeParameterUpperBounds(for: typeParameter.symbol).contains {
            containsNominalSubtype($0, of: owner, sema: sema, visitedTypeParameters: visited)
        }
    default:
        return false
    }
}
