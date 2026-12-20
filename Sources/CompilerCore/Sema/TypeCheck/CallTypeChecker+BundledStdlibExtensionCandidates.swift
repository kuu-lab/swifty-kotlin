import Foundation

// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func collectWorkerMemberCandidates(
        named name: InternedString,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        let names = KnownCompilerNames(interner: interner)
        let instanceName = names.workerExtensionMemberNames.contains(name)
        let companionName = name == names.start || name == interner.intern("fromCPointer")
        guard instanceName || companionName else { return [] }

        let workerFQName = names.kotlinNativeConcurrentWorkerFQName
        guard let owner = driver.helpers.nominalSymbol(
            of: sema.types.makeNonNullable(receiverType), types: sema.types
        ), let ownerSymbol = sema.symbols.symbol(owner) else { return [] }

        // The synthetic Worker companion exposes these bundled extensions as
        // Kotlin/Native members, including through an explicit Companion value.
        let isInstanceMember = instanceName && ownerSymbol.fqName == workerFQName
        let isCompanionMember = companionName && ownerSymbol.fqName == workerFQName + [names.companion]
        guard isInstanceMember || isCompanionMember else { return [] }
        let package = Array(workerFQName.dropLast())
        return sema.symbols.lookupAll(fqName: package + [name]).filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  sema.symbols.isSourceBackedSymbol(candidate),
                  let receiver = sema.symbols.functionSignature(for: candidate)?.receiverType,
                  sema.symbols.parentSymbol(for: candidate) == owner
            else { return false }
            if let file = symbol.declSite?.start.file {
                guard driver.sourceManager?.origin(of: file) == .bundledStdlib else { return false }
            } else if isCompanionMember, !sema.symbols.isImportedStdlibSymbol(candidate) {
                return false
            }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: receiverType, declaredReceiver: receiver, sema: sema
            )
        }
    }

    func isAtomicMigrationReceiver(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let nonNull = sema.types.makeNonNullable(receiverType)
        guard let owner = driver.helpers.nominalSymbol(of: nonNull, types: sema.types),
              let symbol = sema.symbols.symbol(owner)
        else {
            return false
        }
        let fqName = symbol.fqName.map { interner.resolve($0) }.joined(separator: ".")
        switch fqName {
        case "kotlin.concurrent.atomics.AtomicInt",
             "kotlin.concurrent.atomics.AtomicLong",
             "kotlin.concurrent.atomics.AtomicBoolean",
             "kotlin.concurrent.atomics.AtomicReference",
             "kotlin.concurrent.atomics.AtomicNativePtr",
             "kotlin.concurrent.atomics.AtomicIntArray",
             "kotlin.concurrent.atomics.AtomicLongArray",
             "kotlin.concurrent.AtomicInt",
             "kotlin.concurrent.AtomicLong",
             "kotlin.concurrent.AtomicBoolean",
             "kotlin.concurrent.AtomicReference",
             "kotlin.concurrent.AtomicIntArray",
             "kotlin.concurrent.AtomicLongArray",
             "java.util.concurrent.atomic.AtomicInteger",
             "java.util.concurrent.atomic.AtomicLong",
             "java.util.concurrent.atomic.AtomicBoolean",
             "java.util.concurrent.atomic.AtomicReference",
             "java.util.concurrent.atomic.AtomicIntegerArray",
             "java.util.concurrent.atomic.AtomicLongArray",
             "java.util.concurrent.atomic.AtomicReferenceArray":
            return true
        default:
            return false
        }
    }

    /// Instant keeps its value-semantics operations as package-level Kotlin
    /// functions, but its source nominal shell also inherits Any's methods. The
    /// extensions must be preferred when the call site's static receiver is
    /// Instant.
    func collectInstantValueSemanticsCandidates(
        named calleeName: InternedString,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        let knownNames = KnownCompilerNames(interner: interner)
        guard knownNames.instantValueSemanticsMemberNames.contains(calleeName),
              let receiverOwner = driver.helpers.nominalSymbol(
                  of: sema.types.makeNonNullable(receiverType),
                  types: sema.types
              ),
              let receiverSymbol = sema.symbols.symbol(receiverOwner),
              receiverSymbol.fqName == knownNames.kotlinTimeInstantFQName
        else {
            return []
        }

        let kotlinTimePackage = knownNames.kotlinTimePackage
        return sema.symbols.lookupByShortName(calleeName).filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  sema.symbols.isSourceBackedSymbol(candidate),
                  Array(symbol.fqName.dropLast()) == kotlinTimePackage,
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType
            else {
                return false
            }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: receiverType,
                declaredReceiver: declaredReceiver,
                sema: sema
            )
        }
    }

    func collectBundledStdlibExtensionCandidates(
        named calleeName: InternedString,
        receiverType: TypeID,
        requireOperator: Bool = false,
        sourceFile: ASTFile? = nil,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        // This importless-member fallback exists only for the atomic stdlib
        // migration (KSP-672 and the scalar alias mirror): those bundled sources
        // are the live implementation and their synthetic stubs are intentionally
        // skipped. Other bundled stdlib sources (collection/sequence/text HOFs)
        // are dead mirrors whose canonical lowering goes through runtime helpers,
        // so surfacing them here would wrongly pre-empt that path.
        guard isAtomicMigrationReceiver(receiverType, sema: sema, interner: interner) else {
            return []
        }
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        let candidates = sema.symbols.lookupByShortName(calleeName).filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType
            else {
                return false
            }
            if symbol.flags.contains(.synthetic), !symbol.flags.contains(.importedLibrary) {
                return false
            }
            if requireOperator, !symbol.flags.contains(.operatorFunction) {
                return false
            }
            // Property accessor functions share the short names get/set; their
            // parent is a property symbol and must not pollute member lookup.
            if let parentID = sema.symbols.parentSymbol(for: candidate),
               let parentSym = sema.symbols.symbol(parentID),
               parentSym.kind == .property
            {
                return false
            }
            guard let key = BundledDeclarationIndex.memberKey(
                for: symbol,
                symbolID: candidate,
                symbols: sema.symbols,
                types: sema.types,
                interner: interner
            )
            else {
                return false
            }
            let declaredOwnerKey = BundledMemberKey(
                ownerFQName: Array(symbol.fqName.dropLast()),
                name: symbol.name,
                arity: signature.parameterTypes.count
            )
            guard sema.bundledIndex.contains(key)
                || sema.bundledIndex.contains(declaredOwnerKey)
            else {
                return false
            }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: nonNullReceiver,
                declaredReceiver: declaredReceiver,
                sema: sema
            )
        }
        guard !candidates.isEmpty else {
            return []
        }

        // Typealiases for the canonical and legacy atomic packages expand to the
        // same runtime nominal type. When both source implementations are in the
        // symbol table, retain the package selected by the current file's import
        // or package context instead of reporting a false opt-in/overload clash.
        guard let sourceFile,
              let preferredPackage = preferredBundledStdlibPackage(
                  sourceFile: sourceFile,
                  candidates: candidates,
                  receiverType: nonNullReceiver,
                  sema: sema
              )
        else {
            return candidates
        }
        let preferredCandidates = candidates.filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate) else {
                return false
            }
            return Array(symbol.fqName.dropLast()) == preferredPackage
        }
        return preferredCandidates.isEmpty ? candidates : preferredCandidates
    }

    func preferredBundledStdlibPackage(
        sourceFile: ASTFile,
        candidates: [SymbolID],
        receiverType: TypeID,
        sema: SemaModule
    ) -> [InternedString]? {
        let candidateFacts: [(hasSymbol: Bool, package: [InternedString])] = candidates.map { candidate in
            guard let symbol = sema.symbols.symbol(candidate), symbol.fqName.count > 1 else {
                return (false, [])
            }
            return (true, Array(symbol.fqName.dropLast()))
        }
        let candidatePackages = candidateFacts.compactMap { fact in
            fact.hasSymbol ? fact.package : nil
        }
        let hasSourcePackage = candidatePackages.contains(sourceFile.packageFQName)
        let receiverOwner = candidatePackages.isEmpty || hasSourcePackage
            ? nil
            : driver.helpers.nominalSymbol(
                of: sema.types.makeNonNullable(receiverType),
                types: sema.types
            )

        let importFacts: [(path: [InternedString], receiverMatches: Bool)] = sourceFile.imports.map { importDecl in
            let path = importDecl.path
            guard !candidatePackages.contains(path),
                  path.count > 1,
                  candidatePackages.contains(Array(path.dropLast())),
                  let receiverOwner
            else {
                return (path, false)
            }
            let matchesReceiver = sema.symbols.lookupAll(fqName: path).contains { importedID in
                guard let imported = sema.symbols.symbol(importedID) else {
                    return false
                }
                let importedType: TypeID?
                switch imported.kind {
                case .class, .interface, .object, .enumClass, .annotationClass:
                    importedType = sema.types.make(.classType(ClassType(
                        classSymbol: importedID,
                        args: [],
                        nullability: .nonNull
                    )))
                case .typeAlias:
                    importedType = sema.symbols.typeAliasUnderlyingType(for: importedID)
                default:
                    importedType = nil
                }
                guard let importedType,
                      let importedOwner = driver.helpers.nominalSymbol(
                          of: sema.types.makeNonNullable(importedType),
                          types: sema.types
                      )
                else {
                    return false
                }
                return importedOwner == receiverOwner
            }
            return (path, matchesReceiver)
        }

        func encodePath(_ path: [InternedString]) -> [UInt64] {
            [UInt64(path.count)] + path.map { UInt64(UInt32(bitPattern: $0.rawValue)) }
        }

        var words: [UInt64] = [1]
        words.append(contentsOf: encodePath(sourceFile.packageFQName))
        words.append(UInt64(candidateFacts.count))
        for fact in candidateFacts {
            words.append(fact.hasSymbol ? 1 : 0)
            words.append(contentsOf: encodePath(fact.package))
        }
        words.append(UInt64(importFacts.count))
        for fact in importFacts {
            words.append(contentsOf: encodePath(fact.path))
            words.append(fact.receiverMatches ? 1 : 0)
        }
        guard let result = LeanParser.runScan(BundledStdlibPackageSelectionInput(words: words)),
              result.valid == 1
        else {
            return nil
        }
        switch result.kind {
        case 1:
            return sourceFile.packageFQName
        case 2, 3:
            guard result.importIndexPlusOne > 0,
                  let index = Int(exactly: result.importIndexPlusOne - 1),
                  importFacts.indices.contains(index)
            else {
                return nil
            }
            let path = importFacts[index].path
            return result.kind == 2 ? path : Array(path.dropLast())
        default:
            return nil
        }
    }

}
// swiftlint:enable cyclomatic_complexity file_length function_body_length
