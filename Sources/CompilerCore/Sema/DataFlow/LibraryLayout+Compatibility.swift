extension DataFlowSemaPhase {
    private struct StoredVTableIdentity: Hashable {
        let fqName: [InternedString]
        let arity: Int
        let isSuspend: Bool
        let typeSignature: String?
        let accessorTag: Int

        init?(_ entry: ImportedVTableSlotEntry) {
            // Old arity-only function rows cannot identify an overload exactly.
            if entry.propertyAccessorKind == nil,
               entry.typeSignature?.isEmpty != false {
                return nil
            }
            fqName = entry.fqName
            arity = entry.arity
            isSuspend = entry.isSuspend
            typeSignature = entry.typeSignature
            switch entry.propertyAccessorKind {
            case .getter: accessorTag = 1
            case .setter: accessorTag = 2
            case nil: accessorTag = 0
            }
        }
    }

    /// Reject contradictions already proven by current project and selected
    /// project/stdlib superclass records. Missing inherited rows in older compact artifacts are not a
    /// receipt of compatibility, nor are they alone evidence of a mismatch.
    /// Do not remap slots in objects that were compiled against another base.
    func validateImportedProjectVTableCompatibility(
        _ binding: ImportedLibraryBinding,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        bindingForSymbol: (SymbolID) -> ImportedLibraryBinding?
    ) {
        guard !binding.isStdlibArtifact, !binding.isKlib,
              isNominalLayoutTargetSymbol(binding.record.kind),
              binding.record.kind != .interface
        else { return }

        // Decode only the actual direct superclass record, if not already
        // materialized. This does not invoke its semantic layout synthesis,
        // follow its ancestors, or drain unrelated nominal declarations.
        let parents = symbols.directSupertypes(for: binding.symbol).compactMap(bindingForSymbol)
            .filter { $0.record.kind == .class && !$0.isKlib }
        guard parents.count == 1, let parent = parents.first,
              parent.metadataPath != binding.metadataPath
        else { return }
        func reject(_ reason: String) {
            let childName = renderFQName(binding.record.fqName, interner: interner)
            let parentName = renderFQName(parent.record.fqName, interner: interner)
            diagnostics.error(
                "KSWIFTK-LIB-0040",
                "Incompatible inherited vtable layout for '\(childName)' in '\(binding.metadataPath)' "
                    + "against '\(parentName)' in '\(parent.metadataPath)': \(reason). Rebuild the dependent library.",
                range: nil
            )
        }

        guard let childRecord = binding.recordForLayoutCompatibility(),
              let parentRecord = parent.recordForLayoutCompatibility()
        else {
            reject("unable to decode a demanded project nominal layout record")
            return
        }
        // A genuinely older record with no extent is not an explicit
        // contradiction. A present but malformed extent is not trustworthy.
        if !validRecordedVTableExtent(childRecord) || !validRecordedVTableExtent(parentRecord) {
            reject("invalid recorded vtable extent or slot")
            return
        }
        guard let childSize = childRecord.declaredVtableSize,
              let parentSize = parentRecord.declaredVtableSize
        else { return }

        validateStoredVTablePrefix(
            binding, childRecord: childRecord, childSize: childSize,
            parentSize: parentSize, parentEntries: { parentRecord.vtableSlots },
            symbols: symbols, interner: interner, bindingForSymbol: bindingForSymbol,
            reject: reject
        )
    }

    func validateOrDeferImportedSourceVTableCompatibility(
        _ binding: ImportedLibraryBinding,
        state: ImportedLibraryLazyLoaderState,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        guard !binding.isStdlibArtifact, !binding.isKlib,
              isNominalLayoutTargetSymbol(binding.record.kind), binding.record.kind != .interface
        else { return }
        if !state.sourceVTableLayoutsReady {
            state.pendingSourceVTableValidation[binding.symbol] = binding
            return
        }
        validateImportedProjectVTableAgainstSourceParent(
            binding, symbols: symbols, types: types, diagnostics: diagnostics, interner: interner,
            bindingForSymbol: { state.indexedBindingsBySymbol[$0] }
        )
    }

    func finishImportedSourceVTableCompatibility(
        _ work: LibraryImportDeferredWork,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        if let state = work.lazyLoaderState {
            state.sourceVTableLayoutsReady = true
            let pending = state.pendingSourceVTableValidation.values.sorted { $0.symbol.rawValue < $1.symbol.rawValue }
            state.pendingSourceVTableValidation.removeAll()
            for binding in pending {
                validateOrDeferImportedSourceVTableCompatibility(
                    binding, state: state, symbols: symbols, types: types,
                    diagnostics: diagnostics, interner: interner
                )
            }
            return
        }
        // These records have already been eagerly imported; never decode the
        // lazy index to build a source-parent validation list.
        let bindings = work.importedBindings
        let bySymbol = Dictionary(bindings.map { ($0.symbol, $0) }, uniquingKeysWith: { _, latest in latest })
        for binding in bindings {
            validateImportedProjectVTableAgainstSourceParent(
                binding, symbols: symbols, types: types, diagnostics: diagnostics, interner: interner,
                bindingForSymbol: { bySymbol[$0] }
            )
        }
    }

    /// A real authored superclass has no imported binding to decode. Its
    /// completed semantic layout is the corresponding current authority; a
    /// synthetic bootstrap shell is not proof of a changed source layout.
    func validateImportedProjectVTableAgainstSourceParent(
        _ binding: ImportedLibraryBinding,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        bindingForSymbol: (SymbolID) -> ImportedLibraryBinding?
    ) {
        guard !binding.isStdlibArtifact, !binding.isKlib,
              isNominalLayoutTargetSymbol(binding.record.kind), binding.record.kind != .interface
        else { return }
        let sources = symbols.directSupertypes(for: binding.symbol).compactMap { symbols.symbol($0) }
            .filter { parent in
                parent.kind == .class && !parent.flags.contains(.importedLibrary)
                    && (parent.declSite != nil || symbols.sourceFileID(for: parent.id) != nil)
                    && bindingForSymbol(parent.id) == nil
            }
        guard sources.count == 1, let parent = sources.first,
              let layout = symbols.nominalLayout(for: parent.id)
        else { return }
        func reject(_ reason: String) {
            let childName = renderFQName(binding.record.fqName, interner: interner)
            let parentName = renderFQName(parent.fqName, interner: interner)
            diagnostics.error(
                "KSWIFTK-LIB-0040",
                "Incompatible inherited vtable layout for '\(childName)' in '\(binding.metadataPath)' "
                    + "against current source superclass '\(parentName)': \(reason). Rebuild the dependent library.",
                range: nil
            )
        }
        guard let childRecord = binding.recordForLayoutCompatibility() else {
            reject("unable to decode a demanded project nominal layout record")
            return
        }
        guard let childSize = childRecord.declaredVtableSize else { return }
        guard validRecordedVTableExtent(childRecord) else {
            reject("invalid recorded vtable extent or slot")
            return
        }
        validateStoredVTablePrefix(
            binding, childRecord: childRecord, childSize: childSize,
            parentSize: layout.vtableSize, parentEntries: {
                let mangler = NameMangler()
                return layout.vtableSlots.compactMap { id, slot in
                    if let accessor = SyntheticSymbolScheme.decodedPropertyAccessor(id),
                       let property = symbols.symbol(accessor.property) {
                        return ImportedVTableSlotEntry(fqName: property.fqName, arity: 0, isSuspend: false,
                            slot: slot, typeSignature: nil, propertyAccessorKind: accessor.kind == .getter ? .getter : .setter)
                    }
                    if let symbol = symbols.symbol(id), symbol.kind == .property {
                        return ImportedVTableSlotEntry(fqName: symbol.fqName, arity: 0, isSuspend: false,
                            slot: slot, typeSignature: nil, propertyAccessorKind: .getter)
                    }
                    guard let symbol = symbols.symbol(id), symbol.kind == .function,
                          let signature = symbols.functionSignature(for: id)
                    else { return nil }
                    return ImportedVTableSlotEntry(fqName: symbol.fqName, arity: signature.parameterTypes.count,
                        isSuspend: signature.isSuspend, slot: slot,
                        typeSignature: mangler.mangledSignature(for: symbol, symbols: symbols, types: types,
                            nameResolver: { interner.resolve($0) }), propertyAccessorKind: nil)
                }
            }, symbols: symbols, interner: interner, bindingForSymbol: bindingForSymbol,
            reject: reject
        )
    }

    private func validRecordedVTableExtent(_ record: ImportedLibrarySymbolRecord) -> Bool {
        guard let size = record.declaredVtableSize else { return true }
        return (0 ... maximumImportedNominalLayoutValue).contains(size)
            && record.vtableSlots.count <= maximumImportedNominalLayoutValue
            && record.vtableSlots.allSatisfy { (0 ..< size).contains($0.slot) }
    }

    private func validateStoredVTablePrefix(
        _ binding: ImportedLibraryBinding,
        childRecord: ImportedLibrarySymbolRecord,
        childSize: Int,
        parentSize: Int,
        parentEntries: () -> [ImportedVTableSlotEntry],
        symbols: SymbolTable,
        interner: StringInterner,
        bindingForSymbol: (SymbolID) -> ImportedLibraryBinding?,
        reject: (String) -> Void
    ) {
        if childSize < parentSize {
            reject("recorded vtable extent \(childSize) is smaller than the current superclass extent \(parentSize)")
            return
        }

        // Only unambiguous exact persisted identities can be compared. A
        // property accessor is keyed by its distinct getter/setter tag.
        // Old producers often exported only their own rows. Do not build a
        // parent identity index unless a child actually has inherited evidence.
        var parentSlots: [StoredVTableIdentity: Set<Int>]?
        for entry in childRecord.vtableSlots {
            guard let key = StoredVTableIdentity(entry) else { continue }
            let isOwn = Array(entry.fqName.dropLast()) == childRecord.fqName
            if !isOwn {
                if parentSlots == nil {
                    var indexed: [StoredVTableIdentity: Set<Int>] = [:]
                    for parentEntry in parentEntries() {
                        if let identity = StoredVTableIdentity(parentEntry) {
                            indexed[identity, default: []].insert(parentEntry.slot)
                        }
                    }
                    parentSlots = indexed
                }
                if let slots = parentSlots?[key], slots.count == 1, let current = slots.first,
                   current != entry.slot {
                    reject("stored inherited member '\(renderFQName(entry.fqName, interner: interner))' "
                        + "uses slot \(entry.slot), but the current superclass records slot \(current)")
                    return
                }
            }

            // A newly declared ordinary function owns a slot outside the
            // inherited prefix. Actual override functions reuse it. Property
            // override flags are not present in every current producer
            // record, so do not guess their ownership from the getter's name.
            guard entry.slot < parentSize, entry.propertyAccessorKind == nil,
                  isOwn,
                  let signature = entry.typeSignature
            else { continue }
            let candidates = symbols.lookupAll(fqName: entry.fqName).compactMap(bindingForSymbol)
                .filter { candidate in
                    let shell = candidate.record
                    return candidate.metadataPath == binding.metadataPath
                        && shell.kind == .function && shell.arity == entry.arity
                        && shell.isSuspend == entry.isSuspend
                }
            let decoded = candidates.compactMap { $0.recordForLayoutCompatibility() }
            guard decoded.count == candidates.count else {
                reject("unable to decode a demanded own callable layout record")
                return
            }
            let matching = decoded.filter { $0.typeSignature == signature }
            guard matching.count == 1, matching.first?.isOverride == false else { continue }
            reject("non-override member '\(renderFQName(entry.fqName, interner: interner))' "
                + "occupies slot \(entry.slot) inside the current superclass prefix 0..<\(parentSize)")
            return
        }
    }
}
