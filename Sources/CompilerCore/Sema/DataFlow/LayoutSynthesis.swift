
private struct MethodSlotKey: Hashable {
    let name: InternedString
    let arity: Int?
}

extension DataFlowSemaPhase {
    /// KUU-809: `.kklib` metadata is attacker-controlled input. A crafted
    /// artifact can declare an arbitrarily deep acyclic supertype chain (or a
    /// cyclic graph), so the traversal below runs off an explicit worklist —
    /// never the native call stack — and refuses to follow edges beyond these
    /// bounds, reporting them as validation errors instead.
    static let maxNominalLayoutInheritanceDepth = 1024
    static let maxNominalLayoutTypeCount = 1_000_000

    func synthesizeNominalLayouts(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        diagnostics: DiagnosticEngine,
        maxInheritanceDepth: Int = DataFlowSemaPhase.maxNominalLayoutInheritanceDepth,
        maxTypeCount: Int = DataFlowSemaPhase.maxNominalLayoutTypeCount
    ) {
        let nominalKinds: [SymbolKind] = [.class, .interface, .object, .enumClass, .annotationClass]
        // Indexed imported nominals — pending shells and records already
        // materialized alike — are owned by the on-demand imported-layout
        // synthesizer installed below: `nominalLayout(for:)` produces their
        // layout at first real use. Eagerly walking them here decodes member
        // records the program may never reference (KUU-2674).
        let nominalIDs = nominalKinds.flatMap { symbols.symbols(ofKind: $0) }
            .filter { !symbols.hasOnDemandImportedNominalLayout($0) }
            .sorted(by: { $0.rawValue < $1.rawValue })
        if !nominalIDs.isEmpty {
            let topoOrder = buildTopoOrder(
                nominalIDs: nominalIDs,
                symbols: symbols,
                interner: interner,
                diagnostics: diagnostics,
                maxInheritanceDepth: maxInheritanceDepth,
                maxTypeCount: maxTypeCount
            )
            for nominalID in topoOrder {
                synthesizeLayoutForNominal(nominalID, symbols: symbols, types: types, interner: interner)
            }
        }
        // Install after the initial batch so layouts synthesized in that pass
        // cannot re-enter through the on-demand imported-layout callback.
        if symbols.hasLazyImportedMetadataLoader {
            symbols.setImportedLayoutSynthesizer { [self, weak symbols, weak types] symbol in
                guard let symbols, let types else { return }
                synthesizeNominalLayouts(
                    for: [symbol], symbols: symbols, types: types, interner: interner,
                    diagnostics: diagnostics, includeAncestors: true,
                    maxInheritanceDepth: maxInheritanceDepth, maxTypeCount: maxTypeCount
                )
            }
        }
    }

    func synthesizeNominalLayouts(
        for nominalIDs: [SymbolID],
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        diagnostics: DiagnosticEngine,
        includeAncestors: Bool = false,
        maxInheritanceDepth: Int = DataFlowSemaPhase.maxNominalLayoutInheritanceDepth,
        maxTypeCount: Int = DataFlowSemaPhase.maxNominalLayoutTypeCount
    ) {
        guard !nominalIDs.isEmpty else { return }
        let requestedNominals = Set(nominalIDs)
        let topoOrder = buildTopoOrder(
            nominalIDs: nominalIDs,
            symbols: symbols,
            interner: interner,
            diagnostics: diagnostics,
            maxInheritanceDepth: maxInheritanceDepth,
            maxTypeCount: maxTypeCount
        )
        for nominalID in topoOrder where includeAncestors || requestedNominals.contains(nominalID) {
            synthesizeLayoutForNominal(nominalID, symbols: symbols, types: types, interner: interner)
        }
    }

    private func buildTopoOrder(
        nominalIDs: [SymbolID],
        symbols: SymbolTable,
        interner: StringInterner,
        diagnostics: DiagnosticEngine,
        maxInheritanceDepth: Int,
        maxTypeCount: Int
    ) -> [SymbolID] {
        var topoOrder: [SymbolID] = []
        topoOrder.reserveCapacity(min(nominalIDs.count, maxTypeCount))
        var finished: Set<SymbolID> = []
        var inProgress: Set<SymbolID> = []
        var reportedCycleTargets: Set<SymbolID> = []
        var reportedDepthViolation = false
        var reportedCountViolation = false

        func sortedSuperNominals(of symbolID: SymbolID) -> [SymbolID] {
            symbols.directSupertypes(for: symbolID)
                .filter { superID in
                    guard let superSymbol = symbols.symbol(superID) else { return false }
                    return isNominalLayoutTargetSymbol(superSymbol.kind)
                }
                .sorted(by: { $0.rawValue < $1.rawValue })
        }

        for nominalID in nominalIDs {
            if finished.contains(nominalID) { continue }
            if finished.count >= maxTypeCount {
                if !reportedCountViolation {
                    reportedCountViolation = true
                    diagnostics.error(
                        "KSWIFTK-SEMA-SUPER-COUNT",
                        "Nominal type count exceeds the supported maximum of \(maxTypeCount); "
                            + "remaining types keep no synthesized layout.",
                        range: symbols.symbol(nominalID)?.declSite
                    )
                }
                break
            }
            inProgress.insert(nominalID)
            var worklist: [(node: SymbolID, supers: [SymbolID], nextIndex: Int)] = [
                (nominalID, sortedSuperNominals(of: nominalID), 0)
            ]
            while let frame = worklist.last {
                if frame.nextIndex < frame.supers.count {
                    worklist[worklist.count - 1].nextIndex += 1
                    let superNominal = frame.supers[frame.nextIndex]
                    if inProgress.contains(superNominal) {
                        if reportedCycleTargets.insert(superNominal).inserted {
                            let name = symbols.symbol(superNominal)
                                .map { renderFQName($0.fqName, interner: interner) } ?? "?"
                            diagnostics.error(
                                "KSWIFTK-SEMA-SUPER-CYCLE",
                                "Cyclic supertype reference involving \(name); the edge is ignored.",
                                range: symbols.symbol(superNominal)?.declSite
                            )
                        }
                        continue
                    }
                    if finished.contains(superNominal) { continue }
                    if worklist.count >= maxInheritanceDepth {
                        if !reportedDepthViolation {
                            reportedDepthViolation = true
                            diagnostics.error(
                                "KSWIFTK-SEMA-SUPER-DEPTH",
                                "Inheritance chain exceeds the maximum supported depth of "
                                    + "\(maxInheritanceDepth); deeper supertypes are ignored.",
                                range: symbols.symbol(superNominal)?.declSite
                            )
                        }
                        continue
                    }
                    if finished.count + inProgress.count >= maxTypeCount {
                        if !reportedCountViolation {
                            reportedCountViolation = true
                            diagnostics.error(
                                "KSWIFTK-SEMA-SUPER-COUNT",
                                "Nominal type count exceeds the supported maximum of \(maxTypeCount); "
                                    + "remaining types keep no synthesized layout.",
                                range: symbols.symbol(superNominal)?.declSite
                            )
                        }
                        continue
                    }
                    inProgress.insert(superNominal)
                    worklist.append((superNominal, sortedSuperNominals(of: superNominal), 0))
                } else {
                    topoOrder.append(frame.node)
                    inProgress.remove(frame.node)
                    finished.insert(frame.node)
                    worklist.removeLast()
                }
            }
        }
        return topoOrder
    }

    func synthesizeLayoutForNominal(_ nominalID: SymbolID, symbols: SymbolTable, types: TypeSystem, interner: StringInterner) {
        guard let nominalSymbol = symbols.symbol(nominalID) else { return }
        if nominalSymbol.flags.contains(.synthetic),
           symbols.nominalLayout(for: nominalID) != nil
        {
            return
        }

        let directSuperNominals = symbols.directSupertypes(for: nominalID)
            .compactMap { symbols.symbol($0) }
            .filter { isNominalLayoutTargetSymbol($0.kind) }
            .sorted(by: { $0.id.rawValue < $1.id.rawValue })

        let superClass = directSuperNominals.first(where: { $0.kind != .interface })?.id
        let layoutHint = symbols.nominalLayoutHint(for: nominalID)

        let inheritedVtable = superClass.flatMap { symbols.nominalLayout(for: $0)?.vtableSlots } ?? [:]
        let inheritedVtableSize = superClass.flatMap { symbols.nominalLayout(for: $0)?.vtableSize } ?? 0
        var vtableSlots = inheritedVtable
        // Bucketed by the coarse (name, arity, isSuspend) key: two sibling overloads
        // that merely share arity (e.g. `nextBytes(array: ByteArray)` and
        // `nextBytes(size: Int)`) must not be conflated into one vtable slot, so each
        // key can hold multiple candidates disambiguated by parameter types below.
        // Built once from genuine inheritance and never mutated afterwards, so that:
        // (1) a multi-level generic override chain doesn't see spurious "multiple
        // candidates" just because each ancestor level stored its own distinct
        // type-parameter symbols for what is really the same slot — deduped by slot
        // number below; (2) a same-class non-override sibling can never leak into
        // the candidate set that a later override in this same class consults.
        let inheritedCandidatesByKey = vtableInheritedCandidatesByKey(
            inheritedVtableSlots: inheritedVtable, symbols: symbols
        )

        var nextVtableSlot = max(inheritedVtableSize, (vtableSlots.values.max() ?? -1) + 1)
        let ownMethods = Self.orderedOwnMethods(
            for: nominalSymbol,
            symbols: symbols,
            interner: interner
        )
        for method in ownMethods {
            let key = vtableMethodDispatchKey(for: method, symbols: symbols)
            let candidates = inheritedCandidatesByKey[key]
            let parameterTypes = symbols.functionSignature(for: method.id)?.parameterTypes ?? []
            // Only a genuine `override` may reuse an inherited slot: a
            // freshly-declared (non-override) method can share (name, arity) with
            // an unrelated inherited overload without ever being in an override
            // relationship with it (Kotlin disallows two identical-signature
            // siblings, so any same-key sibling is necessarily a distinct overload
            // needing its own slot).
            if method.flags.contains(.overrideMember), let candidates {
                if let matchedSlot = resolveOverriddenVtableSlot(method: method, parameterTypes: parameterTypes, candidates: candidates, symbols: symbols, types: types) {
                    vtableSlots[method.id] = matchedSlot
                    continue
                }
            }
            if let candidates,
               let matchedSlot = resolveImplicitImportedOverrideSlot(
                   method: method,
                   owner: nominalSymbol,
                   declaredVtableSize: layoutHint?.declaredVtableSize,
                   nextVtableSlot: nextVtableSlot,
                   parameterTypes: parameterTypes,
                   candidates: candidates,
                   types: types
               )
            {
                vtableSlots[method.id] = matchedSlot
                continue
            }
            vtableSlots[method.id] = nextVtableSlot
            nextVtableSlot += 1
        }

        // BUG-227: give open/abstract/override properties a vtable slot for
        // their getter (and setter, for `var`) accessor, exactly like methods
        // above, so a property read/write through a base-typed reference
        // dispatches to the actual runtime type's implementation instead of
        // always reading the statically-resolved declaration's own storage.
        // Interfaces are excluded: they have no per-instance field storage of
        // their own and already dispatch stored/abstract properties through
        // the separate itable-relative slot space BUG-141 introduced
        // (kirInterfacePropertyGetterSlots) — this loop must not create a
        // second, inconsistent slot space for the same property there.
        Self.assignPropertyAccessorVtableSlots(
            for: nominalSymbol,
            symbols: symbols,
            inheritedVtable: inheritedVtable,
            vtableSlots: &vtableSlots,
            nextVtableSlot: &nextVtableSlot
        )
        let vtableSize = max(nextVtableSlot, layoutHint?.declaredVtableSize ?? 0)

        let inheritedItable = superClass.flatMap { symbols.nominalLayout(for: $0)?.itableSlots } ?? [:]
        let inheritedItableSize = superClass.flatMap { symbols.nominalLayout(for: $0)?.itableSize } ?? 0
        var itableSlots = inheritedItable
        var nextItableSlot = max(inheritedItableSize, (itableSlots.values.max() ?? -1) + 1)
        for interfaceID in collectInterfaceSupertypes(of: nominalID, symbols: symbols) where itableSlots[interfaceID] == nil {
            itableSlots[interfaceID] = nextItableSlot
            nextItableSlot += 1
        }
        let itableSize = max(nextItableSlot, layoutHint?.declaredItableSize ?? 0)

        let ownFields: [SemanticSymbol] = if nominalSymbol.kind == .interface {
            []
        } else {
            Self.ownMembers(of: nominalSymbol, symbols: symbols)
                .compactMap { member -> SymbolID? in
                    let id = member.id
                    guard let kind = symbols.symbol(id)?.kind else { return nil }
                    switch kind {
                    case .field:
                        return id
                    case .property:
                        guard !symbols.hasExtensionPropertyReceiver(id) else {
                            return nil
                        }
                        // Properties with a dedicated backing field (custom
                        // getter/setter bodies referencing `field`, or Kotlin 2.0
                        // explicit backing fields) store their value in that
                        // symbol's slot, not the property symbol's own — the
                        // property itself has no storage in that case. This must
                        // match the `backingFieldSymbol(for:) ?? propertySymbol`
                        // lookup convention used throughout KIR lowering (reads,
                        // writes, lateinit checks, synthesized toString/equals).
                        guard !symbols.symbol(id)!.flags.contains(.abstractType) else {
                            return nil
                        }
                        // Getter-only computed properties have no instance
                        // storage. Their accessor is the complete
                        // implementation, so do not allocate a field that
                        // would be read as an uninitialized default value.
                        guard !symbols.propertyHasCustomGetter(for: id)
                            || symbols.backingFieldSymbol(for: id) != nil
                        else {
                            return nil
                        }
                        return symbols.backingFieldSymbol(for: id) ?? id
                    default:
                        return nil
                    }
                }
                .sorted(by: { $0.rawValue < $1.rawValue })
                .compactMap { symbols.symbol($0) }
        }
        let ownFieldCount = ownFields.count
        let inheritedFieldCount = superClass.flatMap { symbols.nominalLayout(for: $0)?.instanceFieldCount } ?? 0
        // Keep nominal layout in sync with Runtime.KKObjHeader (typeInfo + flags/size).
        let objectHeaderWords = 2
        let inheritedFieldOffsets = superClass.flatMap { symbols.nominalLayout(for: $0)?.fieldOffsets } ?? [:]
        var fieldOffsets = inheritedFieldOffsets
        var nextFieldOffset = (inheritedFieldOffsets.values.max() ?? (objectHeaderWords - 1)) + 1
        for field in ownFields where fieldOffsets[field.id] == nil {
            fieldOffsets[field.id] = nextFieldOffset
            nextFieldOffset += 1
        }
        let instanceFieldCount = max(inheritedFieldCount + ownFieldCount, layoutHint?.declaredFieldCount ?? 0)
        let inheritedInstanceSizeWords = superClass.flatMap { symbols.nominalLayout(for: $0)?.instanceSizeWords } ?? 0
        let instanceSizeWords = max(
            max(objectHeaderWords + instanceFieldCount, inheritedInstanceSizeWords),
            layoutHint?.declaredInstanceSizeWords ?? 0
        )
        symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: objectHeaderWords,
                instanceFieldCount: instanceFieldCount,
                instanceSizeWords: instanceSizeWords,
                fieldOffsets: fieldOffsets,
                vtableSlots: vtableSlots,
                itableSlots: itableSlots,
                vtableSize: vtableSize,
                itableSize: itableSize,
                superClass: superClass
            ),
            for: nominalID
        )
    }

    func isNominalLayoutTargetSymbol(_ kind: SymbolKind) -> Bool {
        switch kind {
        case .class, .interface, .object, .enumClass, .annotationClass:
            true
        default:
            false
        }
    }

    private func collectInterfaceSupertypes(of symbol: SymbolID, symbols: SymbolTable) -> [SymbolID] {
        var stack: [SymbolID] = symbols.directSupertypes(for: symbol)
        var visited: Set<SymbolID> = []
        var interfaces: [SymbolID] = []

        while let current = stack.popLast() {
            guard visited.insert(current).inserted else {
                continue
            }
            guard let currentSymbol = symbols.symbol(current) else {
                continue
            }

            if currentSymbol.kind == .interface {
                interfaces.append(current)
            }
            let next = symbols.directSupertypes(for: current)
                .sorted(by: { $0.rawValue < $1.rawValue })
            for candidate in next {
                stack.append(candidate)
            }
        }

        return interfaces.sorted(by: { $0.rawValue < $1.rawValue })
    }

    /// Legacy imported metadata can provide only the final vtable size without
    /// per-method slot entries or override flags. If allocating a fresh slot
    /// would exceed that imported size, preserve the metadata layout by reusing
    /// the one compatible inherited slot.
    private func resolveImplicitImportedOverrideSlot(
        method: SemanticSymbol,
        owner: SemanticSymbol,
        declaredVtableSize: Int?,
        nextVtableSlot: Int,
        parameterTypes: [TypeID],
        candidates: [VtableOverrideCandidate],
        types: TypeSystem
    ) -> Int? {
        guard method.flags.contains(.importedLibrary),
              owner.flags.contains(.importedLibrary),
              let declaredVtableSize,
              nextVtableSlot + 1 > declaredVtableSize
        else {
            return nil
        }
        let compatibleSlots = Set(candidates.filter {
            isOverrideVtableParameterMatch(candidateParameterTypes: $0.parameterTypes, overrideParameterTypes: parameterTypes, types: types)
        }.map(\.slot))
        return compatibleSlots.count == 1 ? compatibleSlots.first : nil
    }

    /// For `kotlin.sequences.Sequence` we force `iterator()` to be
    /// assigned vtable slot 0. The runtime helper that traverses source Sequence
    /// objects (`runtimeTraverseSourceSequenceObject`) dispatches `iterator()`
    /// through the Sequence itable using a fixed method slot; keeping that slot
    /// at 0 lets the compiler and runtime agree without passing per-interface
    /// method counts across the ABI.
    private static func orderedOwnMethods(
        for nominalSymbol: SemanticSymbol,
        symbols: SymbolTable,
        interner: StringInterner
    ) -> [SemanticSymbol] {
        let methods = ownMembers(of: nominalSymbol, symbols: symbols)
            .filter { $0.kind == .function }
            // KUU-545: receiver-parented top-level extensions and their
            // extension-member aliases are lookup entries, not dispatchable
            // members. Counting them inflates vtableSize, which shifts the
            // interface property getter region (kirInterfacePropertyGetterSlots
            // bases its slots on vtableSize) and breaks fixed itable slots the
            // runtime registers for runtime-created objects (e.g.
            // CharSequence.length at slot 2). Keep genuine member extensions,
            // which have a dispatch owner, in the layout.
            .filter { method in
                guard !method.flags.contains(.extensionMemberAlias) else { return false }
                let isDeclaredOnOwner = Array(method.fqName.dropLast()) == nominalSymbol.fqName
                return isDeclaredOnOwner || symbols.memberExtensionOwnerSymbol(for: method.id) != nil
            }

        let knownNames = KnownCompilerNames(interner: interner)

        func methodArity(_ method: SemanticSymbol) -> Int? {
            symbols.functionSignature(for: method.id)?.parameterTypes.count
        }

        func slotKey(_ name: InternedString, _ arity: Int?) -> MethodSlotKey {
            MethodSlotKey(name: name, arity: arity)
        }

        func sortedBySlot(_ methods: [SemanticSymbol], slotFor: (SemanticSymbol) -> Int) -> [SemanticSymbol] {
            methods
                .map { (method: $0, slot: slotFor($0)) }
                .sorted { lhs, rhs in
                    if lhs.slot != rhs.slot {
                        return lhs.slot < rhs.slot
                    }
                    return lhs.method.id.rawValue < rhs.method.id.rawValue
                }
                .map { $0.method }
        }

        if nominalSymbol.fqName == knownNames.kotlinCoroutinesCoroutineContextFQName {
            // The runtime bridges use these slots for source-defined contexts.
            let bridgeSlots: [InternedString: Int] = [
                knownNames.get: 0,
                knownNames.fold: 1,
                knownNames.plus: 2,
                interner.intern("minusKey"): 3,
            ]
            return sortedBySlot(methods) { bridgeSlots[$0.name] ?? bridgeSlots.count }
        }

        if nominalSymbol.fqName == knownNames.kotlinCollectionsListFQName {
            // Runtime List bridges dispatch source implementations through
            // the List itable using fixed slots, so every member's slot is
            // pinned independently of synthetic-symbol definition order:
            // get/listIterator(index)/subList occupy slots 0-2, the runtime
            // indexOf/lastIndexOf bridges use slots 6 and 7.
            let listIterator = interner.intern("listIterator")
            let slots: [MethodSlotKey: Int] = [
                slotKey(knownNames.get, 1): 0,
                slotKey(listIterator, 1): 1,
                slotKey(knownNames.subList, 2): 2,
                slotKey(knownNames.iterator, 0): 3,
                slotKey(knownNames.isEmpty, 0): 4,
                slotKey(listIterator, 0): 5,
                slotKey(knownNames.indexOf, 1): 6,
                slotKey(knownNames.lastIndexOf, 1): 7,
            ]
            return sortedBySlot(methods) { method in
                slots[slotKey(method.name, methodArity(method))] ?? 8
            }
        }

        if nominalSymbol.fqName == knownNames.kotlinCollectionsMapFQName {
            // Runtime Map bridges dispatch source implementations through the
            // Map itable: isEmpty/get/containsKey/containsValue occupy method
            // slots 0-3, and the property getters (entries, keys, size,
            // values) are laid out right after them.
            let slots: [InternedString: Int] = [
                knownNames.isEmpty: 0,
                knownNames.get: 1,
                knownNames.containsKey: 2,
                interner.intern("containsValue"): 3,
            ]
            return sortedBySlot(methods) { slots[$0.name] ?? slots.count }
        }

        if nominalSymbol.fqName == knownNames.kotlinCollectionsMutableListFQName {
            // MutableList runtime bridges share these stable source dispatch slots.
            // Preserve the existing subList/set slots for live mutable views.
            let listIterator = interner.intern("listIterator")
            let setFunction = interner.intern("set")
            let removeAt = interner.intern("removeAt")
            let slots: [MethodSlotKey: Int] = [
                slotKey(knownNames.subList, 2): 0,
                slotKey(setFunction, 2): 1,
                slotKey(knownNames.add, 1): 2,
                slotKey(knownNames.add, 2): 3,
                slotKey(knownNames.addAll, 1): 4,
                slotKey(knownNames.addAll, 2): 5,
                slotKey(removeAt, 1): 6,
                slotKey(knownNames.remove, 1): 7,
                slotKey(knownNames.clear, 0): 8,
                slotKey(knownNames.removeAll, 1): 9,
                slotKey(knownNames.retainAll, 1): 10,
                slotKey(listIterator, 0): 11,
                slotKey(listIterator, 1): 12,
            ]
            return sortedBySlot(methods) { method in
                slots[slotKey(method.name, methodArity(method))] ?? 13
            }
        }

        if nominalSymbol.fqName == knownNames.kotlinCollectionsMutableCollectionFQName {
            let slots: [InternedString: Int] = [
                knownNames.add: 0,
                knownNames.addAll: 1,
                knownNames.clear: 2,
                knownNames.remove: 3,
                knownNames.removeAll: 4,
                knownNames.retainAll: 5,
            ]
            return sortedBySlot(methods) { slots[$0.name] ?? slots.count }
        }

        if nominalSymbol.fqName == knownNames.kotlinCollectionsMutableSetFQName {
            // Preserve add/remove/clear slots used by existing source Set bridges.
            let slots: [InternedString: Int] = [
                knownNames.add: 0,
                knownNames.remove: 1,
                knownNames.clear: 2,
                knownNames.addAll: 3,
                knownNames.removeAll: 4,
                knownNames.retainAll: 5,
            ]
            return sortedBySlot(methods) { method in
                guard symbols.isSourceBackedSymbol(method.id) else { return slots.count }
                return slots[method.name] ?? slots.count
            }
        }

        if nominalSymbol.fqName == knownNames.kotlinSequenceFQName {
            let slots: [MethodSlotKey: Int] = [
                slotKey(knownNames.iterator, 0): 0,
            ]
            return sortedBySlot(methods) { method in
                slots[slotKey(method.name, methodArity(method))] ?? 1
            }
        }

        return methods.sorted(by: { $0.id.rawValue < $1.id.rawValue })
    }

    @discardableResult
    static func assignPropertyAccessorVtableSlots(
        for nominalSymbol: SemanticSymbol,
        symbols: SymbolTable,
        inheritedVtable: [SymbolID: Int],
        vtableSlots: inout [SymbolID: Int],
        nextVtableSlot: inout Int
    ) -> Bool {
        let ownAccessorProperties = orderedOwnAccessorProperties(
            for: nominalSymbol,
            symbols: symbols
        )
        var entries: [(getterAccessor: SymbolID, setterAccessor: SymbolID?)] = []
        var inputs: [LeanPropertyAccessorSlotPlanner.Input] = []
        entries.reserveCapacity(ownAccessorProperties.count)
        inputs.reserveCapacity(ownAccessorProperties.count)
        for property in ownAccessorProperties {
            let inheritedProperty = property.flags.contains(.overrideMember)
                ? Self.findInheritedClassProperty(named: property.name, startingAt: nominalSymbol.id, symbols: symbols)
                : nil
            let getterAccessor = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property.id)
            let setterAccessor: SymbolID? = property.flags.contains(.mutable)
                ? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property.id)
                : nil
            entries.append((getterAccessor: getterAccessor, setterAccessor: setterAccessor))
            inputs.append(LeanPropertyAccessorSlotPlanner.Input(
                mutable: property.flags.contains(.mutable),
                inheritedGetterSlot: inheritedProperty.flatMap {
                    inheritedVtable[SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: $0)]
                },
                inheritedSetterSlot: inheritedProperty.flatMap {
                    inheritedVtable[SyntheticSymbolScheme.propertySetterAccessorSymbol(for: $0)]
                }
            ))
        }

        var plannedSlots: [SymbolID: Int] = [:]
        var plannedNextSlot = nextVtableSlot
        var planIsValid = false
        if let plan = LeanPropertyAccessorSlotPlanner.plan(properties: inputs, startSlot: nextVtableSlot),
           plan.assignments.count == entries.count,
           plan.nextSlot >= nextVtableSlot {
            planIsValid = true
            plannedNextSlot = plan.nextSlot
            for (entry, assignment) in zip(entries, plan.assignments) {
                if entry.setterAccessor == nil, assignment.setterSlot != nil {
                    planIsValid = false
                    break
                }
                if entry.setterAccessor != nil, assignment.setterSlot == nil {
                    planIsValid = false
                    break
                }
                plannedSlots[entry.getterAccessor] = assignment.getterSlot
                if let setterAccessor = entry.setterAccessor, let setterSlot = assignment.setterSlot {
                    plannedSlots[setterAccessor] = setterSlot
                }
            }
        }
        if planIsValid {
            vtableSlots.merge(plannedSlots) { _, new in new }
            nextVtableSlot = plannedNextSlot
            return true
        }

        for (property, entry) in zip(ownAccessorProperties, entries) {
            let inheritedProperty = property.flags.contains(.overrideMember)
                ? Self.findInheritedClassProperty(named: property.name, startingAt: nominalSymbol.id, symbols: symbols)
                : nil

            if let inheritedProperty,
               let matchedSlot = inheritedVtable[SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: inheritedProperty)]
            {
                vtableSlots[entry.getterAccessor] = matchedSlot
            } else {
                vtableSlots[entry.getterAccessor] = nextVtableSlot
                nextVtableSlot += 1
            }

            guard let setterAccessor = entry.setterAccessor else { continue }
            if let inheritedProperty,
               let matchedSlot = inheritedVtable[SyntheticSymbolScheme.propertySetterAccessorSymbol(for: inheritedProperty)]
            {
                vtableSlots[setterAccessor] = matchedSlot
            } else {
                vtableSlots[setterAccessor] = nextVtableSlot
                nextVtableSlot += 1
            }
        }
        return false
    }

    private static func orderedOwnAccessorProperties(
        for nominalSymbol: SemanticSymbol,
        symbols: SymbolTable
    ) -> [SemanticSymbol] {
        guard nominalSymbol.kind != .interface else {
            return []
        }
        return ownMembers(of: nominalSymbol, symbols: symbols)
            .filter { $0.kind == .property }
            .filter {
                $0.flags.contains(.openType)
                    || $0.flags.contains(.abstractType)
                    || $0.flags.contains(.overrideMember)
            }
            .sorted(by: { $0.id.rawValue < $1.id.rawValue })
    }

    private static func findInheritedClassProperty(
        named name: InternedString,
        startingAt nominalID: SymbolID,
        symbols: SymbolTable
    ) -> SymbolID? {
        func superclass(of symbolID: SymbolID) -> SymbolID? {
            symbols.directSupertypes(for: symbolID).first { symbols.symbol($0)?.kind == .class }
        }

        var visited: Set<SymbolID> = []
        var current = superclass(of: nominalID)
        while let ancestorID = current, visited.insert(ancestorID).inserted {
            guard let ancestorSym = symbols.symbol(ancestorID) else { return nil }
            let match = ownMembers(of: ancestorSym, symbols: symbols).first { child in
                child.kind == .property && child.name == name && child.visibility != .private
            }
            if let match {
                return match.id
            }
            current = superclass(of: ancestorID)
        }
        return nil
    }

    private static func ownMembers(of nominalSymbol: SemanticSymbol, symbols: SymbolTable) -> [SemanticSymbol] {
        let members = symbols.children(of: nominalSymbol.id).compactMap { symbols.symbol($0) }
        let expectsActualCounterpart = nominalSymbol.flags.contains(.expectDeclaration)
            ? SymbolFlags.actualDeclaration
            : SymbolFlags.expectDeclaration
        guard (nominalSymbol.flags.contains(.expectDeclaration)
                || nominalSymbol.flags.contains(.actualDeclaration)),
              let ownerRange = nominalSymbol.declSite,
              symbols.lookupAll(fqName: nominalSymbol.fqName).contains(where: { candidateID in
                  guard candidateID != nominalSymbol.id,
                        let candidate = symbols.symbol(candidateID)
                  else {
                      return false
                  }
                  return candidate.kind == nominalSymbol.kind
                      && candidate.flags.contains(expectsActualCounterpart)
              })
        else {
            return members
        }

        return members.filter { member in
            if let parent = symbols.parentSymbol(for: member.id) {
                return parent == nominalSymbol.id
            }
            guard let memberRange = member.declSite else {
                return false
            }
            return ownerRange.contains(memberRange)
        }
    }
}
