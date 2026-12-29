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
        let companionName = name == names.start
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
        return KnownCompilerNames(interner: interner).atomicMigrationReceiverFQNames.contains(symbol.fqName)
    }

    /// Older stdlib artifacts expose the Instant overrides as package-level
    /// extensions. New artifacts and bundled source use ordinary members.
    func collectLegacyImportedInstantValueSemanticsCandidates(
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
                  sema.symbols.isImportedStdlibSymbol(candidate),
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

    private func arraySourceCandidates(
        sourceFQName: [InternedString],
        receiverSymbol: SemanticSymbol,
        sema: SemaModule
    ) -> [SymbolID] {
        return sema.symbols.lookupAll(fqName: sourceFQName).filter { candidate in
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signatureReceiver = sema.symbols.functionSignature(for: candidate)?.receiverType,
                  let signatureClass = driver.helpers.nominalSymbol(of: sema.types.makeNonNullable(signatureReceiver), types: sema.types),
                  let signatureSymbol = sema.symbols.symbol(signatureClass)
            else {
                return false
            }
            return signatureSymbol.fqName == receiverSymbol.fqName
        }
    }

    func collectPrimitiveArraySourceMembers(
        named calleeName: InternedString,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        let knownNames = KnownCompilerNames(interner: interner)
        if sema.requiresResolvedLibraryCalls, calleeName == knownNames.withIndex {
            return []
        }
        guard knownNames.primitiveArraySourceMemberNames.contains(calleeName),
              let receiverClass = driver.helpers.nominalSymbol(of: sema.types.makeNonNullable(receiverType), types: sema.types),
              let receiverSymbol = sema.symbols.symbol(receiverClass),
              receiverSymbol.fqName.count == 2,
              receiverSymbol.fqName[0] == knownNames.kotlin,
              receiverSymbol.name != knownNames.array,
              knownNames.isArrayLikeName(receiverSymbol.name)
        else {
            return []
        }

        let sourceFQName = [
            knownNames.kotlin,
            knownNames.collections,
            calleeName,
        ]
        return arraySourceCandidates(
            sourceFQName: sourceFQName, receiverSymbol: receiverSymbol, sema: sema
        )
    }

    func collectArraySourceBackedCandidates(
        named calleeName: InternedString,
        receiverType: TypeID,
        arguments: [CallArgument]? = nil,
        ctx: TypeInferenceContext,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        let knownNames = KnownCompilerNames(interner: interner)
        guard knownNames.arraySourceBackedNames.contains(calleeName),
              let receiverClass = driver.helpers.nominalSymbol(of: sema.types.makeNonNullable(receiverType), types: sema.types),
              let receiverSymbol = sema.symbols.symbol(receiverClass),
              receiverSymbol.fqName.count == 2,
              receiverSymbol.fqName[0] == knownNames.kotlin,
              knownNames.isArrayLikeName(receiverSymbol.name)
        else {
            return []
        }

        let sourceFQName = [
            knownNames.kotlin,
            knownNames.collections,
            calleeName,
        ]
        let sourceCandidates = arraySourceCandidates(
            sourceFQName: sourceFQName, receiverSymbol: receiverSymbol, sema: sema
        )
        let userCandidates = ctx.cachedScopeLookup(calleeName).filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  sema.symbols.isSourceBackedSymbol(candidate),
                  Array(symbol.fqName.dropLast()) != Array(sourceFQName.dropLast()),
                  let declaredReceiver = sema.symbols.functionSignature(for: candidate)?.receiverType
            else {
                return false
            }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: sema.types.makeNonNullable(receiverType),
                declaredReceiver: declaredReceiver,
                sema: sema
            )
        }
        guard !userCandidates.isEmpty || !sourceCandidates.isEmpty else { return [] }
        let fixedArguments = arguments.flatMap { args in
            !args.isEmpty && !args.contains(where: \.isSpread) ? args : nil
        }
        let hasSingleArgument = fixedArguments?.count == 1
        let argumentLabel = hasSingleArgument ? arguments?.first?.label : nil
        let candidates = userCandidates + sourceCandidates
        if let arguments, !userCandidates.isEmpty, !sourceCandidates.isEmpty,
           let applicableTier = applicableArrayExtensionTier(
               candidates, named: calleeName, arguments: arguments, ctx: ctx,
               receiverType: sema.types.makeNonNullable(receiverType)
           ) {
            return applicableTier
        }
        let preferred: Set<SymbolID>
        if fixedArguments != nil, !userCandidates.isEmpty, !sourceCandidates.isEmpty {
            let candidateIDs = Set(candidates)
            // Use the ordinary value lookup order, including single-name
            // imports before package declarations. Equal-tier overloads
            // are kept together for normal ambiguity checking.
            preferred = Set(ctx.valueScopeLookup(calleeName, matching: { candidate in
                guard candidateIDs.contains(candidate),
                      let symbol = sema.symbols.symbol(candidate)
                else { return false }
                return !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
                    && ctx.visibilityChecker.isAccessible(
                        symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                    )
            }).matches)
        } else {
            preferred = []
        }
        func plannerCandidate(
            _ candidate: SymbolID,
            isUserCandidate: Bool
        ) -> LeanArraySourceBackedCandidatesPlanner.Candidate {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let receiver = signature.receiverType
            else {
                preconditionFailure("Array source-backed candidate lost its function signature")
            }
            let labelMatches: Bool
            var parameterTypes = signature.parameterTypes
            if let fixedArguments, fixedArguments.count > 1 {
                // Compare types in call order after the ordinary mapper
                // validates labels and default availability. Keep omitted
                // parameter types in the key so differing full signatures
                // still compete normally.
                if signature.parameterTypes.count >= fixedArguments.count,
                   !signature.valueParameterIsVararg.contains(true),
                   let first = fixedArguments.first,
                   let callRange = ctx.ast.arena.exprRange(first.expr),
                   let mapping = parameterMappingForCallArguments(
                       fixedArguments, in: signature, callRange: callRange, ctx: ctx
                   ) {
                    let mappedIndices = fixedArguments.indices.compactMap { mapping[$0] }
                    let supplied = Set(mappedIndices)
                    labelMatches = mappedIndices.count == fixedArguments.count
                        && supplied.count == fixedArguments.count
                        && mappedIndices.allSatisfy { parameterTypes.indices.contains($0) }
                    if labelMatches {
                        let omitted = signature.parameterTypes.indices.filter { !supplied.contains($0) }
                        parameterTypes = (mappedIndices + omitted).map { signature.parameterTypes[$0] }
                    }
                } else {
                    labelMatches = false
                }
            } else if isUserCandidate, let argumentLabel {
                labelMatches = signature.valueParameterSymbols.first
                    .flatMap { sema.symbols.symbol($0)?.name } == argumentLabel
            } else {
                labelMatches = true
            }
            return LeanArraySourceBackedCandidatesPlanner.Candidate(
                symbol: candidate,
                hasTypeParameters: !signature.typeParameterSymbols.isEmpty,
                hasVararg: signature.valueParameterIsVararg.contains(true),
                isSuspend: signature.isSuspend,
                receiverType: receiver,
                contextReceiverTypes: signature.contextReceiverTypes,
                parameterTypes: parameterTypes,
                labelMatches: labelMatches
            )
        }
        if !preferred.isEmpty {
            var seen = Set<SymbolID>()
            let unique = candidates.filter { seen.insert($0).inserted }
            return LeanArraySourceBackedCandidatesPlanner.select(
                userCandidates: unique.filter(preferred.contains).map { plannerCandidate($0, isUserCandidate: true) },
                sourceCandidates: unique.filter { !preferred.contains($0) }.map { plannerCandidate($0, isUserCandidate: false) },
                shadowedSignatureArity: fixedArguments?.count ?? 0
            )
        }
        return LeanArraySourceBackedCandidatesPlanner.select(
            userCandidates: userCandidates.map { plannerCandidate($0, isUserCandidate: true) },
            sourceCandidates: sourceCandidates.map { plannerCandidate($0, isUserCandidate: false) },
            shadowedSignatureArity: 0
        )
    }

    /// Keep lexical tiers separate from within-tier specificity when the
    /// already-typed call can be probed without choosing a contextual type.
    private func applicableArrayExtensionTier(
        _ candidates: [SymbolID],
        named calleeName: InternedString,
        arguments: [CallArgument],
        ctx: TypeInferenceContext,
        receiverType: TypeID
    ) -> [SymbolID]? {
        let sema = ctx.sema
        let argTypes = arguments.compactMap { sema.bindings.exprTypes[$0.expr] }
        var seen = Set<SymbolID>()
        let unique = candidates.filter { seen.insert($0).inserted }
        guard unique.count > 1, arguments.count >= 2, arguments.count == argTypes.count,
              let first = arguments.first,
              let range = ctx.ast.arena.exprRange(first.expr),
              arguments.allSatisfy({ argument in
                  !argument.isSpread && !ctx.ast.arena.isAnonymousFunction(argument.expr)
                      && ctx.ast.arena.expr(argument.expr)?.isLambdaOrCallableRef != true
              }),
              argTypes.allSatisfy({ $0 != sema.types.errorType && $0 != sema.types.anyType
                  && !sema.types.typeContainsAnyTypeParam($0) })
        else { return nil }

        let signatures = unique.compactMap { sema.symbols.functionSignature(for: $0) }
        guard signatures.count == unique.count,
              Set(signatures.map { $0.parameterTypes.count }).count > 1,
              signatures.allSatisfy({ signature in
                  signature.typeParameterSymbols.isEmpty && signature.contextReceiverTypes.isEmpty
                      && !signature.valueParameterIsVararg.contains(true)
              })
        else { return nil }

        let call = CallExpr(
            range: range,
            calleeName: calleeName,
            args: zip(arguments, argTypes).map { argument, type in
                let literal = integerLiteralValues(argument.expr, ast: ctx.ast)
                return CallArg.source(
                    argument, type: type, callRange: range, ast: ctx.ast,
                    signedIntegerLiteral: literal.signed, unsignedIntegerLiteral: literal.unsigned
                )
            }
        )
        let visible = unique.filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate) else { return false }
            return !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
                && ctx.visibilityChecker.isAccessible(
                    symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                )
        }
        let viable = Set(ctx.resolver.probeCall(
            candidates: visible, call: call, expectedType: nil,
            implicitReceiverType: receiverType, ctx: sema
        ).viableCandidates.map(\.symbol))
        let tier = Set(ctx.valueScopeLookup(calleeName, matching: viable.contains).matches)
        return tier.isEmpty ? nil : unique.filter(tier.contains)
    }
}
// swiftlint:enable cyclomatic_complexity file_length function_body_length
