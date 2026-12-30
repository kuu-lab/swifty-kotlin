import Foundation

// swiftlint:disable function_body_length cyclomatic_complexity

private extension ASTFile {
    func importsExtension(
        _ symbol: SemanticSymbol, from package: [InternedString], as visibleName: InternedString
    ) -> Bool {
        imports.contains { declaration in
            if declaration.isWildcard {
                return declaration.path == package
            }
            return declaration.path == symbol.fqName && (declaration.alias ?? symbol.name) == visibleName
        }
    }
}

extension CallTypeChecker {

    func collectExtensionCallCandidates(
        named calleeName: InternedString,
        memberLookupType: TypeID,
        isSuperCall: Bool,
        supertypeSymbols: Set<SymbolID>,
        ctx: TypeInferenceContext,
        locals: LocalBindings,
        sema: SemaModule,
        interner: StringInterner,
        callShapeMatches: ((SymbolID) -> Bool)? = nil,
        requiresInfix: Bool = false
    ) -> [SymbolID] {
        let knownNames = KnownCompilerNames(interner: interner)
        let nonNullReceiverForScope = sema.types.makeNonNullable(memberLookupType)
        let requiresScopedBitwiseExtension = (nonNullReceiverForScope == sema.types.byteType
            || nonNullReceiverForScope == sema.types.shortType)
            && ["and", "or", "xor", "inv", "shl", "shr", "ushr"].contains(interner.resolve(calleeName))
        // A nearer property is a separate callable namespace. Keep explicitly
        // imported function aliases available while comparing invocation tiers.
        // An imported-library extension whose source twin is compiled into
        // this module (e.g. vendored kotlinx-coroutines over the bundled
        // stdlib copy) must not survive as a second candidate: scope lookup
        // below bypasses `cachedScopeLookup`'s shadowing filter, so apply it
        // here (KUU-4249).
        func notShadowedBySource(_ candidate: SymbolID) -> Bool {
            !ctx.isImportedSymbolShadowedBySource(candidate)
        }
        func recordDeferredConstraints(callSiteReceiver: TypeID, declaredReceiver: TypeID) {
            if let constraints = deferredBuilderReceiverConstraints(
                callSiteReceiver: callSiteReceiver,
                declaredReceiver: declaredReceiver,
                ctx: ctx
            ) {
                ctx.builderInference?.constraints.append(contentsOf: constraints)
            }
        }
        func recordDeferredConstraints(for candidates: [SymbolID], callSiteReceiver: TypeID) {
            guard candidates.count == 1,
                  let candidate = candidates.first,
                  let receiver = sema.symbols.functionSignature(for: candidate)?.receiverType
            else { return }
            recordDeferredConstraints(callSiteReceiver: callSiteReceiver, declaredReceiver: receiver)
        }
        func receiverMatches(_ candidate: SymbolID) -> Bool {
            guard notShadowedBySource(candidate),
                  let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  !requiresInfix || symbol.flags.contains(.infixFunction),
                  let signature = sema.symbols.functionSignature(for: candidate) else { return false }
            guard let recv = signature.receiverType else { return false }
            guard extensionReceiverMatchesDuringBuilderInference(
                callSiteReceiver: nonNullReceiverForScope,
                declaredReceiver: recv,
                ctx: ctx
            ) else { return false }
            if isSuperCall, !supertypeSymbols.isEmpty {
                return sema.symbols.parentSymbol(for: candidate).map { supertypeSymbols.contains($0) } ?? false
            }
            return true
        }
        if !isSuperCall {
            let localFunctionCandidates = ctx.scope.lookup(calleeName, matching: { candidate in
                ctx.cachedSymbol(candidate)?.flags.contains(.localFunction) == true
                    && receiverMatches(candidate)
                    && callShapeMatches?(candidate) != false
            })
            if !localFunctionCandidates.isEmpty {
                recordDeferredConstraints(for: localFunctionCandidates, callSiteReceiver: nonNullReceiverForScope)
                return localFunctionCandidates
            }
        }
        if !isSuperCall,
           let local = locals[calleeName],
           !requiresInfix || sema.symbols.symbol(local.symbol)?.flags.contains(.infixFunction) == true,
           callShapeMatches?(local.symbol) != false,
           let receiver = sema.symbols.functionSignature(for: local.symbol)?.receiverType,
           extensionReceiverMatchesDuringBuilderInference(
               callSiteReceiver: memberLookupType, declaredReceiver: receiver, ctx: ctx
           )
        {
            recordDeferredConstraints(callSiteReceiver: memberLookupType, declaredReceiver: receiver)
            return [local.symbol]
        }
        var scopeCandidates = ctx.valueScopeLookup(calleeName, matching: receiverMatches).matches
        if let callShapeMatches {
            // Walk outward only when the nearer tier has no potentially
            // applicable visible extension. Never merge tiers before comparing
            // receiver specificity: an applicable local Iterable extension
            // still takes precedence over an outer List extension.
            let applicableScopeCandidates = ctx.valueScopeLookup(calleeName, matching: { candidate in
                guard receiverMatches(candidate),
                      let symbol = ctx.cachedSymbol(candidate),
                      !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                      ctx.visibilityChecker.isAccessible(
                          symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                      )
                else { return false }
                return callShapeMatches(candidate)
            }).matches
            if !applicableScopeCandidates.isEmpty {
                scopeCandidates = applicableScopeCandidates
            }
        }
        let dispatchMembers = collectDispatchReceiverMemberExtensionCandidates(
            named: calleeName,
            extensionReceiverType: nonNullReceiverForScope,
            ctx: ctx
        ).filter { candidate in
            notShadowedBySource(candidate)
                && (!requiresInfix || sema.symbols.symbol(candidate)?.flags.contains(.infixFunction) == true)
        }
        if !dispatchMembers.isEmpty {
            scopeCandidates = dispatchMembers
        }
        let primitiveArraySourceCandidates = collectPrimitiveArraySourceMembers(
            named: calleeName,
            receiverType: nonNullReceiverForScope,
            sema: sema,
            interner: interner
        )
        let arrayConversionSourceCandidates = collectArraySourceBackedCandidates(
            named: calleeName,
            receiverType: nonNullReceiverForScope,
            ctx: ctx,
            sema: sema,
            interner: interner
        )
        if !requiresInfix, !arrayConversionSourceCandidates.isEmpty {
            scopeCandidates = arrayConversionSourceCandidates
        } else if !requiresInfix, !primitiveArraySourceCandidates.isEmpty,
                  !(callShapeMatches.map { scopeCandidates.contains(where: $0) } ?? false)
        {
            // Keep a scoped candidate that already matches the ordinary call
            // shape instead of replacing its tier with the registry.
            scopeCandidates = primitiveArraySourceCandidates
        }
        if scopeCandidates.isEmpty, !requiresScopedBitwiseExtension {
            let nonNullReceiver = sema.types.makeNonNullable(memberLookupType)
            let scopedCandidates = Set(ctx.scope.lookupMergingChain(calleeName))
            scopeCandidates = sema.symbols.lookupByShortName(calleeName).filter { candidate in
                guard notShadowedBySource(candidate),
                      let symbol = sema.symbols.symbol(candidate),
                      symbol.kind == .function,
                      !requiresInfix || symbol.flags.contains(.infixFunction),
                      let signature = sema.symbols.functionSignature(for: candidate),
                      let recvType = signature.receiverType
                else { return false }
                // Importless recovery must not surface declarations the use
                // site cannot legally call: an inaccessible bundled internal
                // member can only produce a guaranteed INVISIBLE_MEMBER
                // diagnostic, so it is never a real candidate (KUU-4103).
                guard ctx.visibilityChecker.isAccessible(
                    symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                ) else { return false }
                guard isUnsignedRandomExtensionVisible(symbol, named: calleeName, ctx: ctx) else {
                    return false
                }
                let candidatePackage = Array(symbol.fqName.dropLast())
                let kotlinMathPackage = knownNames.kotlinMathPackage
                let isExplicitlyImportedKotlinMath = {
                    guard candidatePackage == kotlinMathPackage,
                          let sourceFile = ctx.currentASTFile
                    else {
                        return false
                    }
                    if sourceFile.packageFQName == kotlinMathPackage {
                        return true
                    }
                    return sourceFile.imports.contains { importDecl in
                        importDecl.path == kotlinMathPackage
                            || importDecl.path == symbol.fqName
                    }
                }()
                if symbol.flags.contains(.requiresLexicalExtensionScope),
                   !scopedCandidates.contains(candidate) {
                    return false
                }
                let isSourceBackedExtension = sema.symbols.isSourceBackedSymbol(candidate)
                // kotlin.reflect.full is not a Kotlin default import: its
                // extensions are visible only through an explicit import or
                // from the same package (KUU-4070). The short-name fallback
                // must not surface them unqualified — this package check
                // subsumes the earlier findAnnotation-only special case.
                let reflectFullPackage = knownNames.kotlinReflectFullPackage
                if candidatePackage == reflectFullPackage, !scopedCandidates.contains(candidate) {
                    guard let file = ctx.currentASTFile,
                          file.packageFQName == reflectFullPackage
                          || file.importsExtension(symbol, from: candidatePackage, as: calleeName)
                    else { return false }
                }
                // Bundled source-backed extensions obey Kotlin's package
                // visibility: without an explicit import they are only
                // callable from their own package or a default-import
                // package (KUU-4299). The `kotlin.reflect` shim package is the
                // exception: KSP-496 keeps those KClass members importless,
                // while `kotlin.reflect.full` remains gated above. The lenient
                // short-name recovery stays
                // for bundled-stdlib call sites, which rely on it for
                // cross-package helpers such as kotlinx.io.unsafe.
                // Member functions surfaced through this path (for example an
                // interface's `operator fun next` reached via an implementing
                // receiver whose own override hides it from member lookup)
                // are governed by member visibility, not package imports, so
                // the gate only applies to symbols that are not true class
                // members. KSP-INF-011 reparents top-level extensions under
                // their receiver nominal, so a class-like parent alone does
                // not make a symbol a member — true members keep an FQ name
                // nested inside the parent's (e.g.
                // kotlin.collections.Iterator.next).
                let isClassMember = sema.symbols.parentSymbol(for: candidate)
                    .flatMap { sema.symbols.symbol($0) }
                    .map { parent in
                        switch parent.kind {
                        case .class, .interface, .enumClass, .object, .annotationClass:
                            return Array(symbol.fqName.dropLast()) == parent.fqName
                        default:
                            return false
                        }
                    } ?? false
                if isSourceBackedExtension, !scopedCandidates.contains(candidate),
                   !isClassMember,
                   let file = ctx.currentASTFile,
                   driver.sourceManager?.origin(of: ctx.currentFileID) == .user
                {
                    let visibleWithoutImport = candidatePackage == file.packageFQName
                        || candidatePackage == knownNames.kotlinReflectPackage
                        || TypeCheckScopeBuilder().makeDefaultImportPackages(interner: interner)
                            .contains(candidatePackage)
                    guard visibleWithoutImport
                        || file.importsExtension(symbol, from: candidatePackage, as: calleeName)
                    else { return false }
                }
                guard !symbol.flags.contains(.localFunction),
                      symbol.flags.contains(.synthetic) || isSourceBackedExtension else {
                    return false
                }
                // Recover user extensions only from the lexical/import scope;
                // a global short-name match must not expose another package.
                if let file = symbol.declSite?.start.file,
                   driver.sourceManager?.origin(of: file) == .user,
                   !scopedCandidates.contains(candidate)
                {
                    return false
                }
                guard sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil else {
                    return false
                }
                // A member extension declared in a companion is
                // callable only when that companion is in lexical
                // scope or explicitly imported. Scope lookup above
                // already covers both; the global short-name
                // fallback must not expose it to every file.
                // Extensions declared *on* the companion type
                // (e.g. `fun Worker.Companion.start`) are also
                // parented under the companion symbol (KSP-443);
                // they remain visible through normal imports, so
                // only member extensions whose declared receiver
                // is a different type are excluded here.
                if let parent = sema.symbols.parentSymbol(for: candidate),
                   let owner = sema.symbols.parentSymbol(for: parent),
                   sema.symbols.companionObjectSymbol(for: owner) == parent,
                   resolveClassType(recvType, sema: sema)?.classSymbol != parent
                {
                    return false
                }
                // kotlin.math is not a Kotlin default import. Do not let this
                // member fallback bypass an explicit import for either the
                // bundled source declarations or their imported-library forms.
                guard candidatePackage != kotlinMathPackage
                    || isExplicitlyImportedKotlinMath
                else {
                    return false
                }
                if let parentID = sema.symbols.parentSymbol(for: candidate),
                   let parentSym = sema.symbols.symbol(parentID),
                   parentSym.kind == .property
                {
                    return false
                }
                return extensionReceiverMatchesDuringBuilderInference(
                    callSiteReceiver: nonNullReceiver,
                    declaredReceiver: recvType,
                    ctx: ctx
                )
            }
        }
        // Bundled stdlib extensions on flat-representation receivers
        // (e.g. String.startsWith in kotlin.text) live only in scope,
        // but a same-named extension declared in the current package
        // (e.g. File.startsWith) fully shadows them because ordinary
        // scope lookup stops at the innermost binding. Merge the whole
        // scope chain and filter by receiver to recover them.
        if scopeCandidates.isEmpty {
            let nonNullReceiverForChain = sema.types.makeNonNullable(memberLookupType)
            scopeCandidates = ctx.scope.lookupMergingChain(calleeName).filter { candidate in
                guard notShadowedBySource(candidate),
                      let symbol = ctx.cachedSymbol(candidate),
                      symbol.kind == .function,
                      !requiresInfix || symbol.flags.contains(.infixFunction),
                      let signature = sema.symbols.functionSignature(for: candidate),
                      let recv = signature.receiverType
                else { return false }
                if let parentID = sema.symbols.parentSymbol(for: candidate),
                   let parentSym = sema.symbols.symbol(parentID),
                   parentSym.kind == .property
                {
                    return false
                }
                return extensionReceiverMatchesDuringBuilderInference(
                    callSiteReceiver: nonNullReceiverForChain,
                    declaredReceiver: recv,
                    ctx: ctx
                )
            }
        }
        if scopeCandidates.isEmpty {
            scopeCandidates = collectBundledStdlibExtensionCandidates(
                named: calleeName,
                receiverType: memberLookupType,
                sourceFile: ctx.currentASTFile,
                sema: sema,
                interner: interner
            ).filter {
                notShadowedBySource($0)
                    && sema.symbols.symbol($0)?.flags.contains(.requiresLexicalExtensionScope) != true
                    && (!requiresInfix || sema.symbols.symbol($0)?.flags.contains(.infixFunction) == true)
            }
        }
        recordDeferredConstraints(for: scopeCandidates, callSiteReceiver: nonNullReceiverForScope)
        return shadowFilteredExtensionCandidates(scopeCandidates, sema: sema)
    }

    private func shadowFilteredExtensionCandidates(
        _ candidates: [SymbolID],
        sema: SemaModule
    ) -> [SymbolID] {
        func isBundledStdlibDecl(_ symbol: SymbolID) -> Bool {
            if sema.symbols.isImportedStdlibSymbol(symbol) {
                return true
            }
            guard let file = sema.symbols.symbol(symbol)?.declSite?.start.file else {
                return false
            }
            return driver.sourceManager?.origin(of: file)?.isBundledStdlib == true
        }
        let indices = requireLeanResult(leanShadowFilteredSurvivorIndices(
            candidates,
            sema: sema,
            isBundled: isBundledStdlibDecl
        ))
        return indices.map { candidates[$0] }
    }

    private func leanShadowFilteredSurvivorIndices(
        _ candidates: [SymbolID],
        sema: SemaModule,
        isBundled: (SymbolID) -> Bool
    ) -> [Int]? {
        var interner: [AnyHashable: UInt64] = [:]
        func token(for value: AnyHashable) -> UInt64 {
            if let existing = interner[value] {
                return existing
            }
            let next = UInt64(interner.count)
            interner[value] = next
            return next
        }
        var rows: [LeanParser.ExtensionShadowCandidateRow] = []
        rows.reserveCapacity(candidates.count)
        for candidate in candidates {
            let symbol = sema.symbols.symbol(candidate)
            let signature = sema.symbols.functionSignature(for: candidate)
            rows.append(LeanParser.ExtensionShadowCandidateRow(
                id: token(for: candidate),
                fqName: token(for: symbol.map { $0.fqName }),
                receiver: token(for: signature.map { $0.receiverType }),
                params: token(for: signature.map { $0.parameterTypes }),
                returnType: token(for: signature.map { $0.returnType }),
                typeParamArity: UInt64(signature?.typeParameterSymbols.count ?? 0),
                isSuspend: signature?.isSuspend ?? false,
                isBundled: isBundled(candidate),
                signaturePresent: symbol != nil && signature != nil
            ))
        }
        return LeanParser.shadowFilteredExtensionSurvivorIndices(rows: rows)
    }
}

// swiftlint:enable cyclomatic_complexity function_body_length
