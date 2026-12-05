private enum VirtualDispatchOwnerKind: UInt8 {
    case other, nominalClass, interface, property

    init(_ symbol: SemanticSymbol) {
        switch symbol.kind {
        case .class: self = .nominalClass
        case .interface: self = .interface
        case .property: self = .property
        default: self = .other
        }
    }
}

private enum VirtualDispatchInterfaceReceiver: UInt8 {
    case unsupported, nominalClass, interfaceOrTypeParam, matchingIntersection
}

private enum VirtualDispatchInterfaceLayout: UInt8 {
    case unqueried, missing, available
}

func resolveVirtualDispatchKind(
    callee: SymbolID,
    receiverTypeID: TypeID?,
    sema: SemaModule,
    interner: StringInterner
) -> KIRDispatchKind? {
    guard let member = sema.symbols.symbol(callee), member.kind == .function else { return nil }

    let privateMember = member.visibility == .private
    let unownedExtension = !privateMember
        && TypeCheckHelpers().declaresExtensionReceiver(callee, sema: sema, interner: interner)
        && sema.symbols.memberExtensionOwnerSymbol(for: callee) == nil
    // Runtime range boxes provide no Kotlin dispatch tables.
    let rangeReceiver = !privateMember && !unownedExtension && receiverTypeID.map {
        MemberRuntimeDispatch.rangeReceiverKind(for: $0, sema: sema, interner: interner) != nil
    } == true
    guard let ownerID = sema.symbols.parentSymbol(for: callee),
          let owner = sema.symbols.symbol(ownerID)
    else { return nil }
    let ownerKind = VirtualDispatchOwnerKind(owner)
    let rangeOwner = ownerKind == .nominalClass
        && !privateMember && !unownedExtension && !rangeReceiver
        && isRuntimeRangeBoxOwner(owner, interner: interner)

    let jobCompletion = !privateMember && !unownedExtension && !rangeReceiver && !rangeOwner
        && member.name == interner.intern("invokeOnCompletion")
        && owner.fqName == ["kotlinx", "coroutines", "Job"].map(interner.intern)
    let opaqueCoroutineReceiver = jobCompletion
        && mayBeOpaqueCoroutineReceiver(receiverTypeID, sema: sema, interner: interner)

    switch LeanParser.virtualDispatchOwner(VirtualDispatchOwnerInput(
        ownerKind: ownerKind.rawValue,
        memberExtensionProperty: owner.flags.contains(.memberExtension) ? 1 : 0,
        unownedExtension: unownedExtension ? 1 : 0,
        privateMember: privateMember ? 1 : 0,
        rangeReceiver: rangeReceiver ? 1 : 0,
        rangeOwner: rangeOwner ? 1 : 0,
        jobCompletion: jobCompletion ? 1 : 0,
        opaqueCoroutineReceiver: opaqueCoroutineReceiver ? 1 : 0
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
    switch interner.resolve(fqName[2]) {
    case "IntRange", "LongRange", "CharRange", "UIntRange", "ULongRange",
         "IntProgression", "LongProgression", "CharProgression", "UIntProgression", "ULongProgression":
        return true
    default:
        return false
    }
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
        extensionAccessor: member == nil ? 1 : 0,
        anyRuntimeBridge: anyRuntimeBridge ? 1 : 0,
        internalMember: member?.visibility == .internal ? 1 : 0,
        finalMember: member?.flags.contains(.finalMember) == true ? 1 : 0,
        virtualMemberFlag: virtualMemberFlag ? 1 : 0,
        ownerHasSubtypes: hasSubtypes ? 1 : 0,
        ownerAbstract: ownerAbstract ? 1 : 0,
        ownerOpen: ownerOpen ? 1 : 0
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
            receiverKind: receiverKind.rawValue,
            layoutStatus: layout.rawValue,
            hasSubtypes: hasSubtypes ? 1 : 0,
            abstractMember: abstractMember ? 1 : 0,
            synthetic: synthetic ? 1 : 0,
            hasInterfaceSlot: interfaceSlot == nil ? 0 : 1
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
