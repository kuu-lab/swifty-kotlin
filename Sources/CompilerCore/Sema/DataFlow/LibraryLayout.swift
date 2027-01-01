import Foundation
import RuntimeABI

let maximumImportedNominalLayoutValue = 1_000_000

func canonicalizeMangledTypeParameterIDs(_ signature: String) -> String {
    let bytes = Array(signature.utf8)
    return String(decoding: requireLeanResult(LeanParser.canonicalizeMangledTypeParameterIDs(bytes)), as: UTF8.self)
}

extension DataFlowSemaPhase {
    func parseImportedFieldOffsets(
        token: String,
        diagnostics: DiagnosticEngine,
        metadataPath: String,
        ownerFQName: [InternedString],
        interner: StringInterner
    ) -> [ImportedFieldOffsetEntry] {
        let pairs = parseImportedKeySlotPairs(
            token: token,
            diagnostics: diagnostics,
            metadataPath: metadataPath,
            ownerFQName: ownerFQName,
            interner: interner
        )
        return pairs.compactMap { key, offset in
            let fqName = interner.internQualifiedName(key)
            guard !fqName.isEmpty else {
                diagnostics.warning(
                    "KSWIFTK-LIB-0003",
                    "Invalid fieldOffsets entry in metadata at \(metadataPath): \(key)",
                    range: nil
                )
                return nil
            }
            return ImportedFieldOffsetEntry(fqName: fqName, offset: offset)
        }
    }

    func parseImportedVTableSlots(
        token: String,
        diagnostics: DiagnosticEngine,
        metadataPath: String,
        ownerFQName: [InternedString],
        interner: StringInterner
    ) -> [ImportedVTableSlotEntry]? {
        guard token.hasPrefix("v2:") else {
            reportObsoleteVTableSlotEncoding(diagnostics: diagnostics, metadataPath: metadataPath)
            return nil
        }
        let pairs = parseImportedKeySlotPairs(
            token: String(token.dropFirst(3)),
            diagnostics: diagnostics,
            metadataPath: metadataPath,
            ownerFQName: ownerFQName,
            interner: interner,
            separator: "|"
        )
        guard !pairs.contains(where: { $0.0.hasPrefix("property:") }) else {
            reportObsoleteVTableSlotEncoding(diagnostics: diagnostics, metadataPath: metadataPath)
            return nil
        }
        return pairs.compactMap { key, slot in
            let propertyAccessorKind: PropertyAccessorKind?
            let normalizedKey: String
            if key.hasPrefix("pget:") {
                propertyAccessorKind = .getter
                normalizedKey = String(key.dropFirst("pget:".count))
            } else if key.hasPrefix("pset:") {
                propertyAccessorKind = .setter
                normalizedKey = String(key.dropFirst("pset:".count))
            } else {
                propertyAccessorKind = nil
                normalizedKey = key
            }
            if let propertyAccessorKind {
                let fqName = interner.internQualifiedName(normalizedKey)
                guard !fqName.isEmpty else {
                    diagnostics.warning(
                        "KSWIFTK-LIB-0003",
                        "Invalid property accessor vtable entry in metadata at \(metadataPath): \(key)",
                        range: nil
                    )
                    return nil
                }
                return ImportedVTableSlotEntry(
                    fqName: fqName,
                    arity: 0,
                    isSuspend: false,
                    slot: slot,
                    typeSignature: nil,
                    propertyAccessorKind: propertyAccessorKind,
                    runtimeProviderLink: nil
                )
            }
            let runtimeProviderLink: String?
            let methodKey: String
            if key.hasPrefix("rfunc:") {
                let parts = key.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
                guard parts.count == 3, RuntimeABISpec.byName[String(parts[1])] != nil else {
                    diagnostics.error("KSWIFTK-LIB-0024", "Invalid runtime vtable provider in metadata at \(metadataPath): \(key)", range: nil)
                    return nil
                }
                runtimeProviderLink = String(parts[1])
                methodKey = String(parts[2])
            } else {
                runtimeProviderLink = nil
                methodKey = key
            }
            let components = methodKey.split(separator: "#", omittingEmptySubsequences: false).map(String.init)
            if runtimeProviderLink != nil {
                guard components.count == 4, !components[0].isEmpty,
                      let arity = Int(components[1]), arity >= 0,
                      components[2] == "0", !components[3].isEmpty
                else {
                    diagnostics.error("KSWIFTK-LIB-0024", "Malformed runtime vtable reference in metadata at \(metadataPath): \(key)", range: nil)
                    return nil
                }
            }
            guard (components.count == 3 || components.count == 4),
                  let arity = Int(components[1])
            else {
                diagnostics.warning(
                    "KSWIFTK-LIB-0003",
                    "Invalid vtableSlots entry in metadata at \(metadataPath): \(key)",
                    range: nil
                )
                return nil
            }
            let fqName = components[0].split(separator: ".").map { interner.intern(String($0)) }
            guard !fqName.isEmpty else {
                diagnostics.warning(
                    "KSWIFTK-LIB-0003",
                    "Invalid vtableSlots entry in metadata at \(metadataPath): \(key)",
                    range: nil
                )
                return nil
            }
            let suspendToken = components[2].lowercased()
            let isSuspend = suspendToken == "1" || suspendToken == "true"
            let typeSignature: String? = if components.count == 4 {
                components[3]
            } else {
                nil
            }
            return ImportedVTableSlotEntry(
                fqName: fqName,
                arity: max(0, arity),
                isSuspend: isSuspend,
                slot: slot,
                typeSignature: typeSignature,
                propertyAccessorKind: nil,
                runtimeProviderLink: runtimeProviderLink
            )
        }
    }

    func reportObsoleteVTableSlotEncoding(diagnostics: DiagnosticEngine, metadataPath: String) {
        diagnostics.error(
            "KSWIFTK-LIB-0024",
            "Obsolete vtable slot encoding in metadata at \(metadataPath); rebuild the library with a compatible compiler.",
            range: nil
        )
    }

    func parseImportedITableSlots(
        token: String,
        diagnostics: DiagnosticEngine,
        metadataPath: String,
        ownerFQName: [InternedString],
        interner: StringInterner
    ) -> [ImportedITableSlotEntry] {
        let pairs = parseImportedKeySlotPairs(
            token: token,
            diagnostics: diagnostics,
            metadataPath: metadataPath,
            ownerFQName: ownerFQName,
            interner: interner
        )
        return pairs.compactMap { key, slot in
            let fqName = interner.internQualifiedName(key)
            guard !fqName.isEmpty else {
                diagnostics.warning(
                    "KSWIFTK-LIB-0003",
                    "Invalid itableSlots entry in metadata at \(metadataPath): \(key)",
                    range: nil
                )
                return nil
            }
            return ImportedITableSlotEntry(fqName: fqName, slot: slot)
        }
    }

    private func parseImportedKeySlotPairs(
        token: String,
        diagnostics: DiagnosticEngine,
        metadataPath: String,
        ownerFQName: [InternedString],
        interner: StringInterner,
        separator: Character = ","
    ) -> [(String, Int)] {
        let bytes = Array(token.utf8)
        let separatorBytes = Array(String(separator).utf8)
        precondition(separatorBytes.count == 1, "layout key-slot separators must be single-byte")
        let plan = requireLeanResult(LeanParser.parseLayoutKeySlots(bytes, separator: separatorBytes[0]))
        func slice(_ start: Int, _ end: Int) -> String {
            String(decoding: bytes[start ..< end], as: UTF8.self)
        }
        for warning in plan.warnings {
            let entry = slice(warning.entryStart, warning.entryEnd)
            switch warning.reason {
            case .emptyKey:
                diagnostics.warning(
                    "KSWIFTK-LIB-0003",
                    "Malformed metadata slot entry at \(metadataPath): \(entry)",
                    range: nil
                )
            case .missingAt, .trailingAt, .integerConversion:
                diagnostics.warning(
                    "KSWIFTK-LIB-0003",
                    "Malformed metadata slot entry at \(metadataPath): \(entry) (\(renderFQName(ownerFQName, interner: interner)))",
                    range: nil
                )
            }
        }
        return plan.pairs.map { pair in
            (slice(pair.keyStart, pair.keyEnd), pair.slot)
        }
    }

    func applyImportedNominalLayout(
        record: ImportedLibrarySymbolRecord,
        symbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        metadataPath: String,
        interner: StringInterner,
        indexedBindingsBySymbol: [SymbolID: ImportedLibraryBinding]? = nil
    ) {
        let declaredLayoutValues = [
            record.declaredFieldCount,
            record.declaredInstanceSizeWords,
            record.declaredVtableSize,
            record.declaredItableSize,
        ].compactMap { $0 }
        let slotValues = record.fieldOffsets.map(\.offset)
            + record.vtableSlots.map(\.slot)
            + record.itableSlots.map(\.slot)
        guard declaredLayoutValues.allSatisfy({ (0 ... maximumImportedNominalLayoutValue).contains($0) }),
              slotValues.allSatisfy({ (0 ... maximumImportedNominalLayoutValue).contains($0) }),
              record.fieldOffsets.count <= maximumImportedNominalLayoutValue,
              record.vtableSlots.count <= maximumImportedNominalLayoutValue,
              record.itableSlots.count <= maximumImportedNominalLayoutValue
        else {
            diagnoseInvalidImportedLayout(
                diagnostics: diagnostics,
                metadataPath: metadataPath,
                symbol: symbol
            )
            return
        }
        guard !record.fieldOffsets.isEmpty || !record.vtableSlots.isEmpty || !record.itableSlots.isEmpty else {
            return
        }

        var resolvedFieldOffsets: [SymbolID: Int] = [:]
        for entry in record.fieldOffsets {
            guard let fieldSymbol = resolveImportedFieldSymbol(entry.fqName, symbols: symbols) else {
                diagnostics.warning(
                    "KSWIFTK-LIB-0004",
                    "Unknown metadata field symbol in \(metadataPath): \(renderFQName(entry.fqName, interner: interner))",
                    range: nil
                )
                continue
            }
            resolvedFieldOffsets[fieldSymbol] = entry.offset
        }

        var resolvedVTableSlots: [SymbolID: Int] = [:]
        var pendingRuntimeExternalSlots: [RuntimeExternalVTableReference] = []
        for entry in record.vtableSlots {
            if let provider = entry.runtimeProviderLink {
                guard let signature = entry.typeSignature,
                      let size = record.declaredVtableSize, entry.slot < size
                else {
                    diagnostics.error("KSWIFTK-LIB-0024", "Runtime vtable reference has no valid declared extent in metadata at \(metadataPath)", range: nil)
                    continue
                }
                pendingRuntimeExternalSlots.append(RuntimeExternalVTableReference(
                    fqName: entry.fqName, arity: entry.arity, typeSignature: signature,
                    externalLinkName: provider, slot: entry.slot, metadataPath: metadataPath
                ))
                continue
            }
            if let propertyAccessorKind = entry.propertyAccessorKind {
                guard let propertySymbol = resolveImportedPropertySymbol(
                    fqName: entry.fqName,
                    typeSignature: entry.typeSignature,
                    symbols: symbols,
                    types: types,
                    interner: interner
                ) else {
                    let fq = renderFQName(entry.fqName, interner: interner)
                    diagnostics.warning(
                        "KSWIFTK-LIB-0004",
                        "Unknown metadata property accessor vtable symbol in \(metadataPath): \(fq)",
                        range: nil
                    )
                    continue
                }
                let accessorSymbol = SyntheticSymbolScheme.propertyAccessorSymbol(
                    for: propertySymbol,
                    kind: propertyAccessorKind
                )
                resolvedVTableSlots[accessorSymbol] = entry.slot
                continue
            }
            guard let methodSymbol = resolveImportedMethodSymbol(
                fqName: entry.fqName,
                arity: entry.arity,
                isSuspend: entry.isSuspend,
                typeSignature: entry.typeSignature,
                symbols: symbols,
                types: types,
                interner: interner,
                indexedBindingsBySymbol: indexedBindingsBySymbol
            ) else {
                let fq = renderFQName(entry.fqName, interner: interner)
                diagnostics.warning(
                    "KSWIFTK-LIB-0004",
                    "Unknown metadata vtable symbol in \(metadataPath): \(fq) (arity=\(entry.arity), isSuspend=\(entry.isSuspend))",
                    range: nil
                )
                continue
            }
            resolvedVTableSlots[methodSymbol] = entry.slot
        }

        var resolvedITableSlots: [SymbolID: Int] = [:]
        for entry in record.itableSlots {
            guard let interfaceSymbol = resolveImportedInterfaceSymbol(entry.fqName, symbols: symbols) else {
                diagnostics.warning(
                    "KSWIFTK-LIB-0004",
                    "Unknown metadata interface symbol in \(metadataPath): \(entry.fqName)",
                    range: nil
                )
                continue
            }
            resolvedITableSlots[interfaceSymbol] = entry.slot
        }

        // The preflight bounds every declared value, slot and entry count
        // to 0...maximumImportedNominalLayoutValue (1,000,000). Resolution
        // can only drop or coalesce those entries; each resulting dimension
        // is nonnegative and at most 1,000,002 including the object header.
        let objectHeaderWords = 2
        let maxFieldOffsetSize = (resolvedFieldOffsets.values.max() ?? (objectHeaderWords - 1)) + 1
        let instanceFieldCount = max(record.declaredFieldCount ?? 0, resolvedFieldOffsets.count)
        let headerAndFields = objectHeaderWords + instanceFieldCount
        let maxVTableSize = (resolvedVTableSlots.values.max() ?? -1) + 1
        let maxITableSize = (resolvedITableSlots.values.max() ?? -1) + 1
        let instanceSizeWords = max(
            record.declaredInstanceSizeWords ?? 0,
            max(headerAndFields, maxFieldOffsetSize)
        )
        if let declaredVTableSize = record.declaredVtableSize,
           declaredVTableSize < maxVTableSize
        {
            diagnostics.warning(
                "KSWIFTK-LIB-0005",
                "metadata vtable size mismatch at \(metadataPath) for symbol \(symbol.rawValue)",
                range: nil
            )
        }
        if let declaredITableSize = record.declaredItableSize,
           declaredITableSize < maxITableSize
        {
            diagnostics.warning(
                "KSWIFTK-LIB-0005",
                "metadata itable size mismatch at \(metadataPath) for symbol \(symbol.rawValue)",
                range: nil
            )
        }
        let vtableSize = max(record.declaredVtableSize ?? 0, maxVTableSize)
        let itableSize = max(record.declaredItableSize ?? 0, maxITableSize)
        let superClass = symbols.directSupertypes(for: symbol)
            .compactMap { symbols.symbol($0) }
            .first(where: { $0.kind != .interface })?.id

        symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: objectHeaderWords,
                instanceFieldCount: instanceFieldCount,
                instanceSizeWords: instanceSizeWords,
                fieldOffsets: resolvedFieldOffsets,
                vtableSlots: resolvedVTableSlots,
                itableSlots: resolvedITableSlots,
                vtableSize: vtableSize,
                itableSize: itableSize,
                superClass: superClass,
                pendingRuntimeExternalSlots: pendingRuntimeExternalSlots.isEmpty ? nil : pendingRuntimeExternalSlots
            ),
            for: symbol
        )
    }

    private func diagnoseInvalidImportedLayout(
        diagnostics: DiagnosticEngine,
        metadataPath: String,
        symbol: SymbolID
    ) {
        diagnostics.warning(
            "KSWIFTK-LIB-0003",
            "Invalid nominal layout values in metadata at \(metadataPath) for symbol \(symbol.rawValue)",
            range: nil
        )
    }

    private func resolveImportedFieldSymbol(
        _ fqName: [InternedString],
        symbols: SymbolTable
    ) -> SymbolID? {
        symbols.lookupAll(fqName: fqName)
            .compactMap { symbols.symbol($0) }
            .first(where: {
                $0.kind == .field || $0.kind == .property || $0.kind == .backingField
            })?
            .id
    }

    /// Called only when real provider ancestors have completed their own
    /// layouts, not during pre-header import restoration.
    func resolveRuntimeProviderLayout(
        _ layout: NominalLayout, inheritedBy nominal: SymbolID,
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        diagnostics: DiagnosticEngine, bundledSourceFileIDs: Set<Int32>
    ) -> NominalLayout {
        guard let references = layout.pendingRuntimeExternalSlots else { return layout }
        var slots = layout.vtableSlots
        var ancestors: Set<SymbolID> = []
        var parent = nominal
        while let superclass = symbols.directSupertypes(for: parent).first(where: {
            symbols.symbol($0)?.kind == .class
        }), ancestors.insert(superclass).inserted {
            if ancestors.count > Self.maxNominalLayoutInheritanceDepth { break }
            parent = superclass
        }
        let mangler = NameMangler()
        for entry in references {
            let matches = symbols.lookupAll(fqName: entry.fqName).compactMap { candidate -> SymbolID? in
                guard let symbol = symbols.symbol(candidate), symbol.kind == .function,
                      let owner = symbols.parentSymbol(for: candidate), ancestors.contains(owner),
                      let providerLink = MetadataEncoder.referencedRuntimeClassMethodLink(
                        symbol, symbols: symbols, types: types, bundledSourceFileIDs: bundledSourceFileIDs
                      ),
                      providerLink == entry.externalLinkName || Self.isLegacyJobSupportCancelSlot(
                        entry, providerLink: providerLink, interner: interner
                      ),
                      let shape = symbols.functionSignature(for: candidate),
                      shape.parameterTypes.count == entry.arity, !shape.isSuspend
                else { return nil }
                let actual = mangler.mangledSignature(
                    for: symbol, symbols: symbols, types: types, nameResolver: { interner.resolve($0) }
                )
                return actual.utf8.elementsEqual(entry.typeSignature.utf8) ? candidate : nil
            }
            guard matches.count == 1, let method = matches.first,
                  let owner = symbols.parentSymbol(for: method),
                  let providerLayout = symbols.nominalLayout(for: owner),
                  providerLayout.pendingRuntimeExternalSlots == nil,
                  providerLayout.vtableSlots[method] == entry.slot,
                  slots[method].map({ $0 == entry.slot }) ?? true
            else {
                diagnostics.error(
                    "KSWIFTK-LIB-0024",
                    "Incompatible runtime vtable reference in metadata at \(entry.metadataPath): \(renderFQName(entry.fqName, interner: interner)) @\(entry.slot)",
                    range: nil
                )
                continue
            }
            slots[method] = entry.slot
        }
        return NominalLayout(
            objectHeaderWords: layout.objectHeaderWords, instanceFieldCount: layout.instanceFieldCount,
            instanceSizeWords: layout.instanceSizeWords, fieldOffsets: layout.fieldOffsets,
            vtableSlots: slots, itableSlots: layout.itableSlots,
            vtableSize: layout.vtableSize, itableSize: layout.itableSize, superClass: layout.superClass
        )
    }

    /// A pre-checked JobSupport provider recorded the legacy physical export
    /// for this exact inherited slot. Keep that semantic slot reference valid
    /// after the provider adopts its checked ABI; direct old calls still use
    /// the unchanged legacy C export. Do not generalize to other link names.
    static func isLegacyJobSupportCancelSlot(
        _ reference: RuntimeExternalVTableReference, providerLink: String, interner: StringInterner
    ) -> Bool {
        guard reference.fqName == ["kotlinx", "coroutines", "JobSupport", "cancel"].map(interner.intern),
              reference.slot == 7, reference.arity == 1,
              reference.externalLinkName == "kk_job_cancel_with_cause",
              providerLink == "__kk_job_cancel_with_cause_checked",
              let legacy = RuntimeABISpec.byName[reference.externalLinkName],
              let checked = RuntimeABISpec.byName[providerLink],
              !legacy.isThrowing, checked.isThrowing,
              legacy.returnType == checked.returnType,
              checked.parameters.last?.isThrownResult == true
        else { return false }
        return checked.parameters.dropLast().elementsEqual(legacy.parameters)
    }

    private func resolveImportedMethodSymbol(
        fqName: [InternedString],
        arity: Int,
        isSuspend: Bool,
        typeSignature: String?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        indexedBindingsBySymbol: [SymbolID: ImportedLibraryBinding]?
    ) -> SymbolID? {
        let functionSymbols = symbols.lookupAll(fqName: fqName)
            .compactMap { symbols.symbol($0) }
            .filter { $0.kind == .function }
        let candidates = functionSymbols.map { symbol in
            let compact: LeanParser.ImportedMethodCandidate.CompactBinding
            if let record = indexedBindingsBySymbol?[symbol.id]?.record {
                if record.kind == .function {
                    compact = .function(
                        .init(arity: record.arity, isSuspend: record.isSuspend),
                        signature: record.typeSignature
                    )
                } else {
                    compact = .other
                }
            } else {
                compact = .absent
            }
            let shellShape = symbols.importedMemberIndexShape(for: symbol.id).map {
                LeanParser.ImportedMethodShape(
                    arity: $0.arity, isSuspend: symbol.flags.contains(.suspendFunction)
                )
            }
            return LeanParser.ImportedMethodCandidate(symbol: symbol.id, compact: compact, shellShape: shellShape)
        }

        // A member signature can recursively materialize its owner before the
        // signature is stored. Lean can resolve that vtable from the compact index.
        let mangler = NameMangler()
        return LeanParser.resolveImportedMethod(
            shape: .init(arity: arity, isSuspend: isSuspend),
            typeSignature: typeSignature,
            candidates: candidates,
            loadShape: { id in
                symbols.functionSignature(for: id).map {
                    .init(arity: $0.parameterTypes.count, isSuspend: $0.isSuspend)
                }
            },
            mangle: { id in
                mangler.mangledSignature(
                    for: symbols.symbol(id)!,
                    symbols: symbols,
                    types: types,
                    nameResolver: interner.resolve
                )
            }
        )
    }

    private func resolveImportedPropertySymbol(
        fqName: [InternedString],
        typeSignature: String?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> SymbolID? {
        let candidates = symbols.lookupAll(fqName: fqName)
            .compactMap { symbols.symbol($0) }
            .filter { $0.kind == .property }
            .sorted(by: { $0.id.rawValue < $1.id.rawValue })
        if let typeSignature, !typeSignature.isEmpty {
            let mangler = NameMangler()
            let nameResolver: (InternedString) -> String = { interner.resolve($0) }
            if let exact = candidates.first(where: { candidate in
                guard let propertyType = symbols.propertyType(for: candidate.id) else { return false }
                let candidateSig = mangler.encodeType(
                    propertyType,
                    symbols: symbols,
                    types: types,
                    nameResolver: nameResolver
                )
                return candidateSig == typeSignature
            }) {
                return exact.id
            }
        }
        return candidates.first?.id
    }

    private func resolveImportedInterfaceSymbol(
        _ fqName: [InternedString],
        symbols: SymbolTable
    ) -> SymbolID? {
        symbols.lookupAll(fqName: fqName)
            .compactMap { symbols.symbol($0) }
            .first(where: { $0.kind == .interface })?
            .id
    }
}
