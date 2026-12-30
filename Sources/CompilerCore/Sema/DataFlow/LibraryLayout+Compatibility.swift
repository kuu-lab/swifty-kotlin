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

    /// Reject contradictions already proven by the two current project
    /// records. Missing inherited rows in older compact artifacts are not a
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
            .filter { $0.record.kind == .class && !$0.isStdlibArtifact && !$0.isKlib }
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
        func valid(_ record: ImportedLibrarySymbolRecord, size: Int) -> Bool {
            (0 ... maximumImportedNominalLayoutValue).contains(size)
                && record.vtableSlots.count <= maximumImportedNominalLayoutValue
                && record.vtableSlots.allSatisfy { (0 ..< size).contains($0.slot) }
        }
        if childRecord.declaredVtableSize.map({ !valid(childRecord, size: $0) }) == true
            || parentRecord.declaredVtableSize.map({ !valid(parentRecord, size: $0) }) == true {
            reject("invalid recorded vtable extent or slot")
            return
        }
        guard let childSize = childRecord.declaredVtableSize,
              let parentSize = parentRecord.declaredVtableSize
        else { return }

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
                    for parentEntry in parentRecord.vtableSlots {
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
