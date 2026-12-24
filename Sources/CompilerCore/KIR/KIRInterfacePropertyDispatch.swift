/// Property getter slots are laid out *after* the interface's method slots
/// (`[vtableSize, vtableSize + propertyCount)`) so they never collide with
/// method slots and require no change to the persisted `NominalLayout`.

struct KIRInterfacePropertyGetterSlot {
    let propertySymbol: SymbolID?
    let propertyName: InternedString
    let slot: Int
}

func kirEnumEntryDispatchHelper(
    for accessorSymbol: SymbolID,
    in enumSymbol: SymbolID,
    sema: SemaModule,
    interner: StringInterner
) -> SymbolID? {
    guard sema.symbols.symbol(enumSymbol)?.kind == .enumClass,
          let enumInfo = sema.symbols.symbol(enumSymbol)
    else {
        return nil
    }
    let helperName = NameMangler.enumEntryDispatchHelperName(for: accessorSymbol, interner: interner)
    return sema.symbols.lookupAll(fqName: enumInfo.fqName + [helperName]).first { candidate in
        sema.symbols.symbol(candidate)?.kind == .function
            && sema.symbols.parentSymbol(for: candidate) == enumSymbol
            && sema.symbols.enumEntryDispatchBaseSymbol(for: candidate) == accessorSymbol
    }
}

func kirStoredPropertyInheritedInterfaceAccessors(
    propertySymbol: SymbolID,
    ownerSymbol: SymbolID,
    sema: SemaModule
) -> (getter: Bool, setter: Bool) {
    guard let property = sema.symbols.symbol(propertySymbol),
          property.kind == .property,
          let owner = sema.symbols.symbol(ownerSymbol),
          owner.kind == .class,
          !sema.symbols.directSubtypes(of: ownerSymbol).isEmpty
    else {
        return (false, false)
    }

    let ownerGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
    let ownerSetter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: propertySymbol)
    let supportsSetter = property.flags.contains(.mutable)
    var accessors = (getter: false, setter: false)

    var pending = sema.symbols.directSubtypes(of: ownerSymbol)
    var visited: Set<SymbolID> = []
    while let nominal = pending.popLast() {
        guard visited.insert(nominal).inserted else {
            continue
        }
        pending.append(contentsOf: sema.symbols.directSubtypes(of: nominal))

        for interface in kirTransitiveInterfaceSupertypes(of: nominal, sema: sema) {
            guard let interfaceInfo = sema.symbols.symbol(interface) else {
                continue
            }
            for candidate in sema.symbols.lookupAll(fqName: interfaceInfo.fqName + [property.name]) {
                guard let candidateInfo = sema.symbols.symbol(candidate),
                      candidateInfo.kind == .property,
                      sema.symbols.parentSymbol(for: candidate) == interface
                else {
                    continue
                }
                let getterMatches = kirFindOverridePropertyGetter(for: candidate, in: nominal, sema: sema) == ownerGetter
                let candidateIsMutable = candidateInfo.flags.contains(.mutable)
                let setterMatches = supportsSetter && candidateIsMutable
                    && kirFindOverridePropertySetter(for: candidate, in: nominal, sema: sema) == ownerSetter
                let step = LeanParser.inheritedInterfaceAccessorStep(
                    accessors: accessors,
                    supportsSetter: supportsSetter,
                    candidateIsMutable: candidateIsMutable,
                    getterMatches: getterMatches,
                    setterMatches: setterMatches
                )
                accessors = step.accessors
                if step.isComplete {
                    return accessors
                }
            }
        }
    }
    return accessors
}

/// paired with the itable method slot each getter occupies. Ordered by property
/// name so the dispatch site and the registration site agree even when they are
/// in different compilation units (a precompiled library registers the getters,
/// its consumer dispatches through them, and symbol ids differ between the two).
func kirInterfacePropertyGetterSlots(
    interfaceSymbol: SymbolID,
    sema: SemaModule,
    interner: StringInterner
) -> [KIRInterfacePropertyGetterSlot] {
    kirInterfacePropertyLayout(interfaceSymbol: interfaceSymbol, sema: sema, interner: interner).getters
}

func kirInterfacePropertyGetterSlot(
    interfaceProperty: SymbolID,
    interfaceSymbol: SymbolID,
    sema: SemaModule,
    interner: StringInterner,
    cache: KIRNominalDispatchCache? = nil
) -> Int? {
    if let cache {
        return cache.interfacePropertyGetterSlot(
            for: interfaceProperty,
            in: interfaceSymbol,
            sema: sema,
            interner: interner
        )
    }
    return kirInterfacePropertyGetterSlots(interfaceSymbol: interfaceSymbol, sema: sema, interner: interner)
        .first { $0.propertySymbol == interfaceProperty }?
        .slot
}

func kirFindOverridePropertyGetter(
    for interfaceProperty: SymbolID,
    in nominalSymbol: SymbolID,
    sema: SemaModule
) -> SymbolID? {
    guard let propertySym = sema.symbols.symbol(interfaceProperty) else {
        return nil
    }
    // A candidate implements `interfaceProperty` only from the interface
    // that declares it or from a descendant interface — an unrelated
    // interface's same-named member is not an override. `nil` when the owner
    // is unknown keeps the legacy name-only fallback.
    let interfaceOwner = sema.symbols.parentSymbol(for: interfaceProperty)

    var visited: Set<SymbolID> = []
    var current: SymbolID? = nominalSymbol
    while let nominal = current, visited.insert(nominal).inserted {
        guard let ownerSym = sema.symbols.symbol(nominal) else { break }
        let overrideFQName = ownerSym.fqName + [propertySym.name]
        for candidate in sema.symbols.lookupAll(fqName: overrideFQName) {
            guard let candidateSym = sema.symbols.symbol(candidate),
                  candidateSym.kind == .property,
                  sema.symbols.parentSymbol(for: candidate) == nominal
            else {
                continue
            }
            // A `private` member never overrides, so it cannot implement an
            // interface member — e.g. `C`'s `private val c` must not fill
            // `A.c`'s itable slot (kt2477).
            if candidateSym.visibility == .private {
                continue
            }
            // A `static` member never dispatches on an instance: the
            // compiler-provided `E.entries` EnumEntries stub shares the enum
            // class's fqName scope but is not an `I.entries` implementation —
            // its accessor has no KIR body, so registering it leaves a
            // dangling `__itable_impl_` reference at link time (KUU-3807).
            if candidateSym.flags.contains(.static) {
                continue
            }
            return sema.symbols.extensionPropertyGetterAccessor(for: candidate)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: candidate)
        }
        if ownerSym.flags.contains(.synthetic) {
            for candidate in sema.symbols.lookupByShortName(propertySym.name) {
                guard let receiver = sema.symbols.extensionPropertyReceiverType(for: candidate),
                      case let .classType(receiverClass) = sema.types.kind(of: receiver),
                      receiverClass.classSymbol == nominal,
                      let getter = sema.symbols.extensionPropertyGetterAccessor(for: candidate)
                else { continue }
                return getter
            }
        }
        current = kirSuperclass(of: nominal, sema: sema)
    }

    var queue: [SymbolID] = []
    var visitedNominals: Set<SymbolID> = []
    var currentNominal: SymbolID? = nominalSymbol
    while let nominal = currentNominal, visitedNominals.insert(nominal).inserted {
        for supertype in sema.symbols.directSupertypes(for: nominal) {
            if sema.symbols.symbol(supertype)?.kind == .interface {
                queue.append(supertype)
            }
        }
        currentNominal = kirSuperclass(of: nominal, sema: sema)
    }

    var visitedInterfaces: Set<SymbolID> = []
    var bestDefault: (owner: SymbolID, accessor: SymbolID)?
    while !queue.isEmpty {
        let iface = queue.removeFirst()
        guard visitedInterfaces.insert(iface).inserted else { continue }
        for supertype in sema.symbols.directSupertypes(for: iface) {
            if sema.symbols.symbol(supertype)?.kind == .interface {
                queue.append(supertype)
            }
        }
        // An interface unrelated to `interfaceProperty`'s owner cannot hold
        // a default for it: `B.c` is not a `A.c` implementation even when the
        // names collide (kt2477).
        if let interfaceOwner,
           iface != interfaceOwner,
           !kirTransitiveInterfaceSupertypes(of: iface, sema: sema).contains(interfaceOwner)
        {
            continue
        }
        guard let ifaceSym = sema.symbols.symbol(iface) else { continue }
        let ifacePropertyFQName = ifaceSym.fqName + [propertySym.name]
        for candidate in sema.symbols.lookupAll(fqName: ifacePropertyFQName) {
            guard let candidateSym = sema.symbols.symbol(candidate),
                  candidateSym.kind == .property,
                  sema.symbols.parentSymbol(for: candidate) == iface
            else {
                continue
            }
            // A `private` member never overrides — except the interface
            // property's own declaration, which is the required default for
            // its own itable slot even when it is `private`.
            if candidate != interfaceProperty,
               candidateSym.visibility == .private
            {
                continue
            }
            let accessor = sema.symbols.extensionPropertyGetterAccessor(for: candidate)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: candidate)
            if bestDefault == nil || (bestDefault.map {
                iface != $0.owner && sema.types.isNominalSubtypeSymbol(iface, of: $0.owner)
            } == true) {
                bestDefault = (iface, accessor)
            }
            break
        }
    }

    return bestDefault?.accessor
}

private func kirFindOverridePropertyGetter(
    named propertyName: InternedString,
    in nominalSymbol: SymbolID,
    sema: SemaModule
) -> SymbolID? {
    guard let ownerSym = sema.symbols.symbol(nominalSymbol) else {
        return nil
    }
    let overrideFQName = ownerSym.fqName + [propertyName]
    for candidate in sema.symbols.lookupAll(fqName: overrideFQName) {
        guard let candidateSym = sema.symbols.symbol(candidate),
              candidateSym.kind == .property,
              sema.symbols.parentSymbol(for: candidate) == nominalSymbol
        else {
            continue
        }
        if candidateSym.visibility == .private {
            continue
        }
        if candidateSym.flags.contains(.static) {
            continue
        }
        return sema.symbols.extensionPropertyGetterAccessor(for: candidate)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: candidate)
    }
    return nil
}

/// dispatch, paired with the itable slot each setter occupies. Setter slots
/// are laid out *after* every getter slot (`[vtableSize + getterCount, ...)`)
/// so a setter registration can never collide with a getter registration for
struct KIRInterfacePropertySetterSlot {
    let propertySymbol: SymbolID
    let propertyName: InternedString
    let slot: Int
}

func kirInterfacePropertySetterSlot(
    interfaceProperty: SymbolID,
    interfaceSymbol: SymbolID,
    sema: SemaModule,
    interner: StringInterner,
    cache: KIRNominalDispatchCache
) -> Int? {
    cache.interfacePropertySetterSlot(
        for: interfaceProperty,
        in: interfaceSymbol,
        sema: sema,
        interner: interner
    )
}

func kirFindOverridePropertySetter(
    for interfaceProperty: SymbolID,
    in nominalSymbol: SymbolID,
    sema: SemaModule
) -> SymbolID? {
    guard let propertySym = sema.symbols.symbol(interfaceProperty) else {
        return nil
    }
    let interfaceOwner = sema.symbols.parentSymbol(for: interfaceProperty)

    var visited: Set<SymbolID> = []
    var current: SymbolID? = nominalSymbol
    while let nominal = current, visited.insert(nominal).inserted {
        guard let ownerSym = sema.symbols.symbol(nominal) else { break }
        let overrideFQName = ownerSym.fqName + [propertySym.name]
        for candidate in sema.symbols.lookupAll(fqName: overrideFQName) {
            guard let candidateSym = sema.symbols.symbol(candidate),
                  candidateSym.kind == .property,
                  sema.symbols.parentSymbol(for: candidate) == nominal
            else {
                continue
            }
            if candidateSym.visibility == .private {
                continue
            }
            if candidateSym.flags.contains(.static) {
                continue
            }
            return sema.symbols.extensionPropertySetterAccessor(for: candidate)
                ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: candidate)
        }
        current = kirSuperclass(of: nominal, sema: sema)
    }

    var queue: [SymbolID] = []
    var visitedNominals: Set<SymbolID> = []
    var currentNominal: SymbolID? = nominalSymbol
    while let nominal = currentNominal, visitedNominals.insert(nominal).inserted {
        for supertype in sema.symbols.directSupertypes(for: nominal) {
            if sema.symbols.symbol(supertype)?.kind == .interface {
                queue.append(supertype)
            }
        }
        currentNominal = kirSuperclass(of: nominal, sema: sema)
    }

    var visitedInterfaces: Set<SymbolID> = []
    var bestDefault: (owner: SymbolID, accessor: SymbolID)?
    while !queue.isEmpty {
        let iface = queue.removeFirst()
        guard visitedInterfaces.insert(iface).inserted else { continue }
        for supertype in sema.symbols.directSupertypes(for: iface) {
            if sema.symbols.symbol(supertype)?.kind == .interface {
                queue.append(supertype)
            }
        }
        if let interfaceOwner,
           iface != interfaceOwner,
           !kirTransitiveInterfaceSupertypes(of: iface, sema: sema).contains(interfaceOwner)
        {
            continue
        }
        guard let ifaceSym = sema.symbols.symbol(iface) else { continue }
        let ifacePropertyFQName = ifaceSym.fqName + [propertySym.name]
        for candidate in sema.symbols.lookupAll(fqName: ifacePropertyFQName) {
            guard let candidateSym = sema.symbols.symbol(candidate),
                  candidateSym.kind == .property,
                  sema.symbols.parentSymbol(for: candidate) == iface
            else {
                continue
            }
            if candidate != interfaceProperty,
               candidateSym.visibility == .private
            {
                continue
            }
            let accessor = sema.symbols.extensionPropertySetterAccessor(for: candidate)
                ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: candidate)
            if bestDefault == nil || (bestDefault.map {
                iface != $0.owner && sema.types.isNominalSubtypeSymbol(iface, of: $0.owner)
            } == true) {
                bestDefault = (iface, accessor)
            }
            break
        }
    }

    return bestDefault?.accessor
}

func appendObjectItablePropertyGetterRegistrations<C: RangeReplaceableCollection>(
    objectValue: KIRExprID,
    nominalSymbol: SymbolID,
    sema: SemaModule,
    cache: KIRNominalDispatchCache,
    arena: KIRArena,
    interner: StringInterner,
    interfaceFilter: SymbolID? = nil,
    instructions: inout C
) where C.Element == KIRInstruction {
    guard let objectLayout = sema.symbols.nominalLayout(for: nominalSymbol) else {
        return
    }

    let intType = sema.types.intType
    let registerCallee = interner.intern("kk_object_register_itable_method")
    let interfaceSupertypes = cache.transitiveInterfaceSupertypes(of: nominalSymbol, sema: sema)

    for interfaceSymbol in interfaceSupertypes {
        if let interfaceFilter, interfaceSymbol != interfaceFilter { continue }
        let getterSlots = cache.interfacePropertyGetterSlots(
            for: interfaceSymbol,
            sema: sema,
            interner: interner
        )
        guard !getterSlots.isEmpty else {
            continue
        }

        let ifaceSlot = Int64(objectLayout.itableSlots[interfaceSymbol] ?? 0)
        let ifaceSlotExpr = arena.appendExpr(.intLiteral(ifaceSlot), type: intType)
        instructions.append(.constValue(result: ifaceSlotExpr, value: .intLiteral(ifaceSlot)))

        for getterSlot in getterSlots {
            let implGetter: SymbolID?
            if let propertySymbol = getterSlot.propertySymbol {
                let interfaceGetter = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
                    ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
                implGetter = kirEnumEntryDispatchHelper(
                    for: interfaceGetter,
                    in: nominalSymbol,
                    sema: sema,
                    interner: interner
                ) ?? kirFindOverridePropertyGetter(
                    for: propertySymbol, in: nominalSymbol, sema: sema
                )
            } else {
                implGetter = kirFindOverridePropertyGetter(
                    named: getterSlot.propertyName,
                    in: nominalSymbol,
                    sema: sema
                )
            }
            guard let implGetter else {
                continue
            }

            synthesizeEnumBasePropertyGetterIfNeeded(
                implGetter,
                sema: sema,
                arena: arena,
                interner: interner
            )

            // A concrete String/primitive getter must implement the erased
            // return ABI of an interface property such as Entry<K,V>. Build
            // this adapter without a driver so boxed enum registrations use
            // the same contract as ordinary constructor registrations.
            var registeredGetter = implGetter
            if let interfaceProperty = getterSlot.propertySymbol,
               let interfaceReturn = sema.symbols.propertyType(for: interfaceProperty) {
                let interfaceReceiver = sema.types.make(.classType(ClassType(
                    classSymbol: interfaceSymbol, args: [], nullability: .nonNull
                )))
                let implementationProperty = sema.symbols.propertySymbol(forAccessor: implGetter)
                let implementationFn = arena.function(for: implGetter)
                let implementationReturn = implementationFn?.returnType
                    ?? implementationProperty.flatMap { sema.symbols.propertyType(for: $0) }
                    ?? sema.symbols.functionSignature(for: implGetter)?.returnType
                if let implementationReturn {
                    let implementationReceiver = implementationFn?.params.first?.type
                        ?? sema.symbols.functionSignature(for: implGetter)?.receiverType
                        ?? sema.types.make(.classType(ClassType(
                            classSymbol: nominalSymbol, args: [], nullability: .nonNull
                        )))
                    registeredGetter = itableBridgeSymbolForMethod(
                        interfaceMethod: interfaceProperty, implementation: implGetter,
                        nominalSymbol: nominalSymbol,
                        interfaceSignature: FunctionSignature(
                            receiverType: interfaceReceiver, parameterTypes: [],
                            returnType: interfaceReturn, canThrow: true
                        ),
                        implementationSignature: FunctionSignature(
                            receiverType: implementationReceiver, parameterTypes: [],
                            returnType: implementationReturn, canThrow: true
                        ),
                        arena: arena, sema: sema, interner: interner
                    )
                }
            }

            let methodSlot = Int64(getterSlot.slot)
            let methodSlotExpr = arena.appendExpr(.intLiteral(methodSlot), type: intType)
            instructions.append(.constValue(result: methodSlotExpr, value: .intLiteral(methodSlot)))

            let methodFnExpr = arena.appendExpr(.symbolRef(registeredGetter), type: intType)
            instructions.append(.constValue(result: methodFnExpr, value: .symbolRef(registeredGetter)))

            let registerResult = arena.appendTemporary(type: intType)
            instructions.append(.call(
                callee: registerCallee,
                arguments: [objectValue, ifaceSlotExpr, methodSlotExpr, methodFnExpr],
                result: registerResult,
                canThrow: false
            ))
        }
    }
}

private func synthesizeEnumBasePropertyGetterIfNeeded(
    _ getterSymbol: SymbolID,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner
) {
    guard arena.function(for: getterSymbol) == nil,
          let decoded = SyntheticSymbolScheme.decodedPropertyAccessor(getterSymbol),
          decoded.kind == .getter,
          let property = sema.symbols.symbol(decoded.property),
          property.kind == .property,
          let ownerSymbol = sema.symbols.parentSymbol(for: decoded.property),
          let ownerSym = sema.symbols.symbol(ownerSymbol),
          ownerSym.kind == .enumClass,
          property.flags.contains(.synthetic),
          let propertyType = sema.symbols.propertyType(for: decoded.property)
    else {
        return
    }

    let isOrdinal = property.name == interner.intern("ordinal")
        && propertyType == sema.types.intType
    // Source-backed enums synthesize `$enumOrdinalToName$` in
    // DataEnumSealedSynthesisPass; call it by bare name so this getter is
    // valid even when the helper's Sema symbol does not exist yet —
    // codegen resolves unnamed calls by name + arity once the helper is
    // synthesized (same contract as `emitEnumOrdinalBoxCall`). Imported
    // .kklib enums carry the helper in their artifact and resolve by
    // symbol. Header-only synthetic enums have neither, so their accessor
    // stays body-less as before.
    let isName = property.name == interner.intern("name")
        && propertyType == sema.types.stringType
        && enumBoxingHasOrdinalNameHelper(ownerSym, symbols: sema.symbols, interner: interner)
    guard isOrdinal || isName else {
        return
    }

    let ownerType = sema.types.make(.classType(ClassType(
        classSymbol: ownerSymbol, args: [], nullability: .nonNull
    )))
    let receiverSymbol = SyntheticSymbolScheme.receiverParameterSymbol(for: decoded.property)
    let receiver = arena.appendExpr(.symbolRef(receiverSymbol), type: ownerType)
    let result = arena.appendTemporary(type: propertyType)
    let nameHelperCallee = NameMangler.enumOrdinalToNameHelperName(for: ownerSym, interner: interner)
    let nameHelperSymbol = isName
        ? sema.symbols.lookupAll(fqName: ownerSym.fqName + [nameHelperCallee]).first { id in
            sema.symbols.symbol(id).map { $0.kind == .function } ?? false
        }
        : nil
    let valueCall: KIRInstruction = if isOrdinal {
        .call(
            callee: interner.intern("kk_unbox_int"),
            arguments: [receiver],
            result: result,
            canThrow: false
        )
    } else {
        .call(
            symbol: nameHelperSymbol,
            callee: nameHelperCallee,
            arguments: [receiver],
            result: result,
            canThrow: false
        )
    }

    let function = KIRFunction(
        symbol: getterSymbol,
        name: interner.intern("get"),
        params: [KIRParameter(symbol: receiverSymbol, type: ownerType)],
        returnType: propertyType,
        body: [
            .beginBlock,
            .constValue(result: receiver, value: .symbolRef(receiverSymbol)),
            valueCall,
            .returnValue(result),
            .endBlock,
        ],
        isSuspend: false,
        isInline: false
    )
    sema.symbols.setFunctionSignature(
        FunctionSignature(receiverType: ownerType, parameterTypes: [], returnType: propertyType),
        for: getterSymbol
    )
    _ = arena.appendDecl(.function(function))
}

func appendObjectItablePropertySetterRegistrations<C: RangeReplaceableCollection>(
    objectValue: KIRExprID,
    nominalSymbol: SymbolID,
    sema: SemaModule,
    cache: KIRNominalDispatchCache,
    arena: KIRArena,
    interner: StringInterner,
    interfaceFilter: SymbolID? = nil,
    instructions: inout C
) where C.Element == KIRInstruction {
    guard let objectLayout = sema.symbols.nominalLayout(for: nominalSymbol) else {
        return
    }

    let intType = sema.types.intType
    let registerCallee = interner.intern("kk_object_register_itable_method")
    let interfaceSupertypes = cache.transitiveInterfaceSupertypes(of: nominalSymbol, sema: sema)

    for interfaceSymbol in interfaceSupertypes {
        if let interfaceFilter, interfaceSymbol != interfaceFilter { continue }
        let setterSlots = cache.interfacePropertySetterSlots(
            for: interfaceSymbol,
            sema: sema,
            interner: interner
        )
        guard !setterSlots.isEmpty else {
            continue
        }

        let ifaceSlot = Int64(objectLayout.itableSlots[interfaceSymbol] ?? 0)
        let ifaceSlotExpr = arena.appendExpr(.intLiteral(ifaceSlot), type: intType)
        instructions.append(.constValue(result: ifaceSlotExpr, value: .intLiteral(ifaceSlot)))

        for setterSlot in setterSlots {
            let interfaceSetter = sema.symbols.extensionPropertySetterAccessor(for: setterSlot.propertySymbol)
                ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: setterSlot.propertySymbol)
            guard let implSetter = kirEnumEntryDispatchHelper(
                for: interfaceSetter,
                in: nominalSymbol,
                sema: sema,
                interner: interner
            ) ?? kirFindOverridePropertySetter(
                for: setterSlot.propertySymbol, in: nominalSymbol, sema: sema
            ) else {
                continue
            }

            // An implementation such as `String` has a more specific setter
            // ABI than the erased type parameter in `A<T>.set(T)`. Register a
            // bridge with the interface ABI, just as the getter path does for
            // generic return types.
            var registeredSetter = implSetter
            if let interfaceParameter = sema.symbols.propertyType(for: setterSlot.propertySymbol) {
                let interfaceReceiver = sema.types.make(.classType(ClassType(
                    classSymbol: interfaceSymbol, args: [], nullability: .nonNull
                )))
                let implementationProperty = sema.symbols.propertySymbol(forAccessor: implSetter)
                let implementationFn = arena.function(for: implSetter)
                let implementationOwner = implementationProperty.flatMap {
                    sema.symbols.parentSymbol(for: $0)
                }
                let implementationReceiver = implementationFn?.params.first?.type
                    ?? sema.symbols.functionSignature(for: implSetter)?.receiverType
                    ?? implementationOwner.flatMap { owner in
                        sema.symbols.symbol(owner).map {
                            sema.types.make(.classType(ClassType(
                                classSymbol: $0.id, args: [], nullability: .nonNull
                            )))
                        }
                    }
                let implementationParameter = implementationFn?.params.last?.type
                    ?? sema.symbols.functionSignature(for: implSetter)?.parameterTypes.last
                    ?? implementationProperty.flatMap { sema.symbols.propertyType(for: $0) }
                if let implementationReceiver, let implementationParameter {
                    let implementationSignature = sema.symbols.functionSignature(for: implSetter)
                    registeredSetter = itableBridgeSymbolForMethod(
                        interfaceMethod: setterSlot.propertySymbol,
                        implementation: implSetter,
                        nominalSymbol: nominalSymbol,
                        interfaceSignature: FunctionSignature(
                            receiverType: interfaceReceiver,
                            parameterTypes: [interfaceParameter],
                            returnType: sema.types.unitType,
                            canThrow: true
                        ),
                        implementationSignature: FunctionSignature(
                            receiverType: implementationReceiver,
                            parameterTypes: [implementationParameter],
                            returnType: implementationFn?.returnType ?? sema.types.unitType,
                            canThrow: implementationSignature?.canThrow ?? true
                        ),
                        arena: arena,
                        sema: sema,
                        interner: interner
                    )
                }
            }

            let methodSlot = Int64(setterSlot.slot)
            let methodSlotExpr = arena.appendExpr(.intLiteral(methodSlot), type: intType)
            instructions.append(.constValue(result: methodSlotExpr, value: .intLiteral(methodSlot)))

            let methodFnExpr = arena.appendExpr(.symbolRef(registeredSetter), type: intType)
            instructions.append(.constValue(result: methodFnExpr, value: .symbolRef(registeredSetter)))

            let registerResult = arena.appendTemporary(type: intType)
            instructions.append(.call(
                callee: registerCallee,
                arguments: [objectValue, ifaceSlotExpr, methodSlotExpr, methodFnExpr],
                result: registerResult,
                canThrow: false
            ))
        }
    }
}
