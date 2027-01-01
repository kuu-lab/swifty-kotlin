extension CallTypeChecker {
    func scopeCallCandidatesAfterInapplicableMembers(
        named name: InternedString,
        args: [CallArgument],
        range: SourceRange,
        explicitTypeArgs: [TypeID],
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> (candidates: [SymbolID], excludedMembers: Set<SymbolID>, knownApplicableMembers: Set<SymbolID>) {
        let ordinary = scopeCallCandidatesConsideringImplicitReceivers(
            named: name, args: args, range: range, ctx: ctx
        )
        let original = applicableImplicitExtensionTier(
            ordinary, named: name, args: args, range: range,
            explicitTypeArgs: explicitTypeArgs, ctx: ctx, locals: locals
        ) ?? ordinary
        guard locals[name] == nil,
              let activeReceiver = ctx.implicitReceiverType ?? ctx.implicitReceiverMemberLookupEntries().first?.type
        else {
            return (original, [], [])
        }
        let sema = ctx.sema
        let receiverEntries = ctx.implicitReceiverMemberLookupEntries()
        guard !receiverEntries.isEmpty, receiverEntries[0].type == activeReceiver else {
            return (original, [], [])
        }

        func rawWord(_ symbol: SymbolID) -> UInt64 {
            UInt64(bitPattern: Int64(symbol.rawValue))
        }

        func symbolID(_ word: UInt64) -> SymbolID {
            SymbolID(rawValue: Int32(truncatingIfNeeded: word))
        }

        func symbolIDs(_ words: [UInt64]) -> [SymbolID] {
            words.map(symbolID)
        }

        func symbolSet(_ words: [UInt64]) -> Set<SymbolID> {
            Set(symbolIDs(words))
        }

        func receiverMask(for candidate: SymbolID) -> [UInt64] {
            var mask = [UInt64](repeating: 0, count: (receiverEntries.count + 63) / 64)
            guard let declared = sema.symbols.functionSignature(for: candidate)?.receiverType else {
                return mask
            }
            for (index, entry) in receiverEntries.enumerated()
            where sema.types.isSubtype(entry.type, declared) {
                mask[index / 64] |= UInt64(1) << (index % 64)
            }
            return mask
        }

        func candidateFacts(
            _ candidate: SymbolID,
            visibleMembers: Set<SymbolID>
        ) -> MemberApplicabilityScopeCandidateFacts {
            MemberApplicabilityScopeCandidateFacts(
                symbol: rawWord(candidate),
                regularNominal: isRegularNominalScopeMember(candidate, ctx: ctx),
                scopeExtension: isScopeExtensionCandidate(candidate, ctx: ctx),
                dslBlocked: ctx.isCandidateBlockedByDslMarker(candidate),
                visible: visibleMembers.contains(candidate),
                admissible: sema.symbols.isSourceBackedSymbol(candidate)
                    || sema.symbols.symbol(candidate)?.flags.contains(.synthetic) == false,
                receiverMask: receiverMask(for: candidate)
            )
        }

        let collectedInitialMembers = driver.helpers.collectMemberFunctionCandidates(
            named: name, receiverType: activeReceiver, sema: sema, interner: ctx.interner
        )
        let initiallyEligibleMembers = collectedInitialMembers.filter {
            isRegularNominalScopeMember($0, ctx: ctx)
                && !ctx.isCandidateBlockedByDslMarker($0)
                && (sema.symbols.isSourceBackedSymbol($0)
                    || sema.symbols.symbol($0)?.flags.contains(.synthetic) == false)
        }
        let visibleInitialMembers = Set(ctx.filterByVisibility(initiallyEligibleMembers).visible)
        let initialFacts = collectedInitialMembers.map {
            candidateFacts($0, visibleMembers: visibleInitialMembers)
        }
        let originalUnblocked = original.filter { !ctx.isCandidateBlockedByDslMarker($0) }
        let visibleOriginal = Set(ctx.filterByVisibility(originalUnblocked).visible)
        let originalFacts = original.map {
            candidateFacts($0, visibleMembers: visibleOriginal)
        }

        let seed = LeanParser.memberApplicabilityScopeSeed(
            receiverCount: receiverEntries.count,
            original: originalFacts,
            initialMembers: initialFacts
        )
        guard seed.action == .probe else {
            return (symbolIDs(seed.final), symbolSet(seed.excluded), symbolSet(seed.known))
        }
        guard seed.receiver < receiverEntries.count else {
            preconditionFailure("Lean member-applicability scope selection returned an invalid receiver")
        }

        var members = symbolIDs(seed.probe)
        var receiver = receiverEntries[seed.receiver].type
        var excludedOrder = seed.excluded
        while true {
            let verdict = closedMemberInputApplicability(
                members, args: args, range: range, explicitTypeArgs: explicitTypeArgs,
                receiverType: receiver, name: name, ctx: ctx, locals: locals
            )
            let afterProbe = LeanParser.memberApplicabilityScopeAfterProbe(
                verdict: verdict,
                original: original.map(rawWord),
                current: members.map(rawWord),
                excluded: excludedOrder
            )
            if afterProbe.action == .final {
                return (symbolIDs(afterProbe.final), symbolSet(afterProbe.excluded), symbolSet(afterProbe.known))
            }
            guard afterProbe.action == .retryNeeded else {
                preconditionFailure("Lean member-applicability probe returned an invalid action")
            }
            excludedOrder = afterProbe.excluded
            let excluded = symbolSet(excludedOrder)
            // Keep lexical/import tiers. Do not search the global short-name
            // table, which would admit missing imports or private declarations.
            let retryScope = ctx.scope.lookup(name, matching: { candidate in
                guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                return LeanParser.memberApplicabilityScopeAdmission(
                    excluded: excluded.contains(candidate),
                    kind: LeanParser.symbolKindTransportOrdinal(symbol.kind),
                    dslBlocked: ctx.isCandidateBlockedByDslMarker(candidate),
                    accessible: ctx.visibilityChecker.isAccessible(
                        symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                    )
                )
            })
            // Once rejected nominal members have been excluded, a lexical
            // extension retry follows the same applicable import tiers as
            // a call that had no nominal member candidate.
            let applicableExtensions = applicableImplicitExtensionTier(
                retryScope, named: name, args: args, range: range,
                explicitTypeArgs: explicitTypeArgs, ctx: ctx, locals: locals, excluding: excluded
            )
            let next = applicableExtensions ?? retryScope
            let nextUnblocked = next.filter { !ctx.isCandidateBlockedByDslMarker($0) }
            let visibleNext = Set(ctx.filterByVisibility(nextUnblocked).visible)
            let retry = LeanParser.memberApplicabilityScopeRetry(
                receiverCount: receiverEntries.count,
                next: next.map { candidateFacts($0, visibleMembers: visibleNext) },
                excluded: excludedOrder
            )
            if retry.action == .final {
                let selected = symbolIDs(retry.final)
                // Individually viable scope extensions settle the tier just as
                // a viable nominal member does. An ambiguity within that tier
                // must not trigger lower-tier recovery.
                let known = symbolSet(retry.known).union(
                    selected.filter(Set(applicableExtensions ?? []).contains)
                )
                return (selected, symbolSet(retry.excluded), known)
            }
            guard retry.action == .probe, retry.receiver < receiverEntries.count else {
                preconditionFailure("Lean member-applicability retry returned an invalid plan")
            }
            members = symbolIDs(retry.probe)
            receiver = receiverEntries[retry.receiver].type
            excludedOrder = retry.excluded
        }
    }

    private func applicableImplicitExtensionTier(
        _ original: [SymbolID],
        named name: InternedString,
        args: [CallArgument],
        range: SourceRange,
        explicitTypeArgs: [TypeID],
        ctx: TypeInferenceContext,
        locals: LocalBindings,
        excluding excluded: Set<SymbolID> = []
    ) -> [SymbolID]? {
        guard locals[name] == nil,
              !original.isEmpty, let file = ctx.currentASTFile
        else { return nil }
        let originalExtensions = original.allSatisfy { isScopeExtensionCandidate($0, ctx: ctx) }
        let originalPackageFunctions = !originalExtensions && original.allSatisfy { candidate in
            guard let symbol = ctx.cachedSymbol(candidate), symbol.kind == .function,
                  !symbol.flags.contains(.localFunction),
                  Array(symbol.fqName.dropLast()) == file.packageFQName,
                  let signature = ctx.sema.symbols.functionSignature(for: candidate),
                  signature.receiverType == nil
            else { return false }
            if let parent = ctx.sema.symbols.parentSymbol(for: candidate),
               ctx.sema.symbols.symbol(parent)?.kind != .package
            {
                return false
            }
            return true
        }
        guard originalExtensions || originalPackageFunctions else { return nil }
        let explicitImports = file.imports.filter { !$0.isWildcard && ($0.alias ?? $0.path.last) == name }
        let sema = ctx.sema
        let usesDefaultImportTier = explicitImports.isEmpty
        let imported: [SymbolID]
        let defaultReceiverTower: ImplicitReceiverLookupTower?
        if usesDefaultImportTier {
            // A package nonreceiver function must not conceal an applicable
            // extension supplied by an implicit receiver's default imports.
            // Keep the actual scope authority; do not search global names.
            guard originalPackageFunctions else { return nil }
            let tower = ctx.implicitReceiverLookupTower()
            // A hidden receiver has its own diagnostic/tower semantics. Do
            // not promote a farther default import across that receiver.
            guard !tower.entries.isEmpty, tower.hiddenReceiverTypes.isEmpty else { return nil }
            defaultReceiverTower = tower
            var scope: Scope? = ctx.scope
            while let current = scope as? BaseScope, !(current is DefaultImportScope) {
                scope = current.parent
            }
            guard let defaultScope = scope as? DefaultImportScope else { return nil }
            imported = defaultScope.candidates(for: name).filter { isScopeExtensionCandidate($0, ctx: ctx) }
            guard !imported.isEmpty else { return nil }
        } else {
            defaultReceiverTower = nil
            imported = explicitImports.flatMap { sema.symbols.lookupAll(fqName: $0.path) }
            guard !imported.isEmpty, imported.allSatisfy({ isScopeExtensionCandidate($0, ctx: ctx) }) else {
                return nil
            }
        }

        func visibleExtension(_ candidate: SymbolID) -> Bool {
            guard !excluded.contains(candidate),
                  isScopeExtensionCandidate(candidate, ctx: ctx),
                  let symbol = ctx.cachedSymbol(candidate),
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                  !ctx.isCandidateBlockedByDslMarker(candidate),
                  ctx.visibilityChecker.isAccessible(
                      symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                  )
            else { return false }
            return true
        }

        func fixedInputCall(allowImplicitNumericLiteral: Bool = false) -> CallExpr? {
            // Boolean and String inputs have a fixed final type. The
            // package-function case can also probe known nonnull primitive
            // locals. Explicit generic calls may additionally use a fixed
            // nongeneric nominal local. Only the deferred explicit-import
            // package-function probe may supply implicit numeric literals,
            // with ordinary signed-literal evidence, not a guessed width.
            var callArgs: [CallArg] = []
            for argument in args {
                guard !argument.isSpread, !argument.isTrailingLambda else { return nil }
                let type: TypeID
                var signedIntegerLiteral: Int64? = nil
                switch ctx.ast.arena.expr(argument.expr) {
                case .boolLiteral:
                    type = sema.types.booleanType
                case .stringLiteral:
                    type = sema.types.stringType
                case .longLiteral where !explicitTypeArgs.isEmpty || allowImplicitNumericLiteral:
                    // A parsed Long is already fixed (including wide
                    // unsuffixed literals); do not give it narrowing evidence.
                    type = sema.types.longType
                case let .nameRef(localName, _):
                    guard let local = locals[localName] else { return nil }
                    let known = local.type
                    if known != sema.types.booleanType, known != sema.types.stringType {
                        guard originalPackageFunctions || !explicitTypeArgs.isEmpty else { return nil }
                        switch sema.types.kind(of: known) {
                        case .primitive(_, .nonNull):
                            break
                        case let .classType(nominal) where !explicitTypeArgs.isEmpty:
                            // Ordinary initialized values carry their current
                            // (possibly smart-cast) local type. No contextual
                            // invocation, classifier value or open generic
                            // carrier should participate in this probe.
                            guard local.isInitialized,
                                  ctx.whenSubjectTypes[argument.expr] == nil,
                                  localName != KnownCompilerNames(interner: ctx.interner).thisName,
                                  let symbol = ctx.cachedSymbol(local.symbol),
                                  symbol.kind == .local || symbol.kind == .valueParameter,
                                  nominal.nullability == .nonNull,
                                  sema.types.allTypeArguments(for: nominal).isEmpty,
                                  isClosedMemberInputType(known, sema: sema),
                                  sema.types.allTypeParameterSymbols(for: nominal.classSymbol).isEmpty
                            else { return nil }
                        default:
                            return nil
                        }
                    }
                    type = known
                default:
                    guard !explicitTypeArgs.isEmpty || allowImplicitNumericLiteral,
                          isContextualizableIntegerLiteral(argument.expr, ast: ctx.ast),
                          let value = integerLiteralValues(argument.expr, ast: ctx.ast).signed
                    else { return nil }
                    type = ExprTypeChecker.intLiteralType(
                        expectedType: nil, sema: sema, literalValue: value
                    )
                    signedIntegerLiteral = value
                }
                callArgs.append(CallArg.source(argument, type: type, callRange: range, ast: ctx.ast,
                                               signedIntegerLiteral: signedIntegerLiteral))
            }
            return CallExpr(range: range, calleeName: name, args: callArgs,
                            explicitTypeArgs: explicitTypeArgs)
        }

        // Explicit generic applications with genuinely fixed inputs can use
        // the ordinary pure probe, with the usual signed integer literal
        // evidence. Do not infer callbacks or deferred type parameters
        // to choose an import tier.
        let explicitFixedCall: CallExpr?
        if explicitTypeArgs.isEmpty {
            explicitFixedCall = nil
        } else {
            guard originalExtensions, ctx.builderInference == nil,
                  explicitTypeArgs.allSatisfy({ isClosedMemberInputType($0, sema: sema) }),
                  let call = fixedInputCall()
            else { return nil }
            explicitFixedCall = call
        }
        let closedPackageExtensions = originalExtensions
            && (explicitFixedCall != nil || fixedInputCall() == nil)
            && original.allSatisfy { candidate in
                guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                return !symbol.flags.contains(.localFunction)
                    && Array(symbol.fqName.dropLast()) == file.packageFQName
            }
        guard explicitFixedCall == nil || closedPackageExtensions else { return nil }
        if originalPackageFunctions || closedPackageExtensions {
            // Nonreceiver package functions sit below an applicable imported
            // extension of an implicit receiver. A truly local
            // function is not in this package-only group. Use the normal
            // closed-input overload probe, including literal and default
            // argument mapping; do not guess deferred/contextual arguments.
            let importedSet = Set(imported)
            for entry in defaultReceiverTower?.entries ?? ctx.implicitReceiverMemberLookupEntries() {
                // For competing package extensions, preserve the receiver
                // already chosen by ordinary scope lookup. An outer imported
                // extension must not displace a nearer local/package extension.
                if closedPackageExtensions, !original.contains(where: {
                    callCandidateDeclaredReceiver($0, matchesTowerEntryType: entry.type, ctx: ctx)
                }) {
                    continue
                }
                let tier = ctx.valueScopeLookup(name, matching: { candidate in
                    guard (usesDefaultImportTier || closedPackageExtensions || importedSet.contains(candidate)),
                          visibleExtension(candidate) else { return false }
                    return callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: entry.type, ctx: ctx)
                }).matches
                if usesDefaultImportTier, !tier.isEmpty, !tier.allSatisfy(importedSet.contains) {
                    // Do not bypass another lexical/import tier or alter its
                    // deferred resolution in this default-import recovery.
                    return nil
                }
                if closedPackageExtensions {
                    // Only promote the genuinely visible explicit tier over
                    // the same receiver's package tier. Unknown applicability
                    // must not trigger another receiver or lower-tier probe.
                    guard !tier.isEmpty, tier.allSatisfy(importedSet.contains) else { return nil }
                }
                guard !tier.isEmpty else { continue }
                let applicability: MemberApplicabilityScopeVerdict = if explicitFixedCall != nil {
                    .deferred
                } else {
                    closedMemberInputApplicability(
                        tier, args: args, range: range, explicitTypeArgs: explicitTypeArgs,
                        receiverType: entry.type, name: name, ctx: ctx, locals: locals
                    )
                }
                switch applicability {
                case .applicable:
                    return tier
                case .inapplicable:
                    if closedPackageExtensions { return nil }
                    continue
                case .deferred:
                    // Default-import promotion needs proven closed inputs.
                    // Leave generic/contextual cases on the existing path.
                    guard !usesDefaultImportTier else { return nil }
                    // A generic declaration may have a deferred signature even
                    // though its actual inputs are fixed. Probe the same
                    // ordinary tier without inventing an input type, then let
                    // normal resolution choose among all of its declarations.
                    guard let call = explicitFixedCall ?? fixedInputCall(
                        allowImplicitNumericLiteral: originalPackageFunctions
                    ),
                          !ctx.resolver.probeCall(
                              candidates: tier, call: call, expectedType: nil,
                              implicitReceiverType: entry.type, ctx: sema
                          ).viableCandidates.isEmpty
                    else { return nil }
                    return tier
                }
            }
            return nil
        }

        guard let call = fixedInputCall() else { return nil }
        for entry in ctx.implicitReceiverMemberLookupEntries() {
            let tier = ctx.valueScopeLookup(name, matching: { candidate in
                guard visibleExtension(candidate) else { return false }
                return !ctx.resolver.probeCall(
                    candidates: [candidate], call: call, expectedType: nil,
                    implicitReceiverType: entry.type, ctx: sema
                ).viableCandidates.isEmpty
            }).matches
            if !tier.isEmpty { return tier }
        }
        return nil
    }

    func isRegularNominalScopeMember(_ candidate: SymbolID, ctx: TypeInferenceContext) -> Bool {
        let symbols = ctx.sema.symbols
        guard let symbol = symbols.symbol(candidate), symbol.kind == .function,
              symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
              let owner = symbols.parentSymbol(for: candidate), let ownerInfo = symbols.symbol(owner),
              [.class, .interface, .enumClass, .object].contains(ownerInfo.kind),
              symbol.fqName == ownerInfo.fqName + [symbol.name],
              symbols.functionSignature(for: candidate)?.receiverType != nil
        else { return false }
        return true
    }

    func implicitReceiverMayForbidProjectedWrite(_ receiver: TypeID, sema: SemaModule) -> Bool {
        switch sema.types.kind(of: receiver) {
        case let .classType(nominal):
            return sema.types.allTypeArguments(for: nominal).contains { argument in
                switch argument {
                case .out, .star: return true
                case .in: return false
                case let .invariant(type):
                    if case let .typeParam(parameter) = sema.types.kind(of: type) {
                        return parameter.capture?.writeForbidden == true
                    }
                    return false
                }
            }
        case let .intersection(parts):
            return parts.contains { implicitReceiverMayForbidProjectedWrite($0, sema: sema) }
        default:
            return false
        }
    }

    /// A uniquely scoped, already-bound zero-argument ordinary function
    /// with a fixed result cannot acquire a different generic result from
    /// the enclosing overload. Do not infer it again for projection checks.
    func isBoundFixedReturnWriteInput(
        _ expr: ExprID, type: TypeID, ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        guard case let .call(callee, typeArgs, args, _) = ctx.ast.arena.expr(expr),
              typeArgs.isEmpty, args.isEmpty,
              case let .nameRef(name, _) = ctx.ast.arena.expr(callee),
              let binding = sema.bindings.callBinding(for: expr),
              ctx.scope.lookup(name) == [binding.chosenCallee],
              sema.symbols.symbol(binding.chosenCallee)?.kind == .function,
              let signature = sema.symbols.functionSignature(for: binding.chosenCallee),
              signature.receiverType == nil, signature.typeParameterSymbols.isEmpty,
              signature.parameterTypes.isEmpty, signature.contextReceiverTypes.isEmpty,
              signature.contextParameterSymbols.isEmpty,
              signature.returnType == type, type != sema.types.errorType
        else { return false }
        return !ctx.implicitReceiverMemberLookupEntries().contains { entry in
            !driver.helpers.collectMemberFunctionCandidates(
                named: name, receiverType: entry.type, sema: sema, interner: ctx.interner
            ).isEmpty
        }
    }

    /// A concrete lower-bound context is available only for an ordinary
    /// nominal member's covariant projected write parameter. Use the same
    /// variance proof as the diagnostic, not the receiver's readable upper.
    func projectedNestedWriteLowerContext(
        candidate: SymbolID, receiverType: TypeID, parameterIndex: Int,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        guard isRegularNominalScopeMember(candidate, ctx: ctx),
              !allowsProjectedReceiverUnsafeVariance(candidate, sema: sema, interner: ctx.interner),
              let signature = sema.symbols.functionSignature(for: candidate),
              signature.classTypeParameterCount > 0,
              signature.parameterTypes.indices.contains(parameterIndex),
              let variance = sema.types.buildVarianceProjectionSubstitutions(
                  receiverType: receiverType, signature: signature, symbols: sema.symbols
              )
        else { return nil }
        let parameterType = signature.parameterTypes[parameterIndex]
        let unsafeSymbols = signature.valueParameterUnsafeVarianceTypeParameterSymbols.indices.contains(parameterIndex)
            ? signature.valueParameterUnsafeVarianceTypeParameterSymbols[parameterIndex] : []
        let forbidden = variance.writeForbiddenSymbols.filter {
            sema.types.typeContainsTypeParam(parameterType, symbol: $0) && !unsafeSymbols.contains($0)
        }
        return sema.types.projectedCovariantWriteLowerBound(
            parameterType: parameterType, forbiddenOccurrences: forbidden,
            nullableWriteSymbols: variance.nullableWriteSymbols
        )
    }

    func projectedNestedWriteExpectedTypes(
        candidates: [SymbolID], receiverType: TypeID, args: [CallArgument],
        range: SourceRange, ctx: TypeInferenceContext
    ) -> [Int: TypeID] {
        guard !candidates.isEmpty, implicitReceiverMayForbidProjectedWrite(receiverType, sema: ctx.sema),
              ctx.builderInference == nil
        else { return [:] }
        var result: [Int: TypeID] = [:]
        for index in args.indices where !args[index].isSpread
            && isInferableNestedCallExpr(args[index].expr, ast: ctx.ast) {
            let contexts = candidates.compactMap { candidate -> TypeID? in
                guard let signature = ctx.sema.symbols.functionSignature(for: candidate),
                      let mapping = parameterMappingForCallArguments(args, in: signature, callRange: range, ctx: ctx),
                      mapping.count == args.count,
                      Set(mapping.values).count == signature.parameterTypes.count,
                      let parameter = mapping[index],
                      !signature.valueParameterIsVararg.indices.contains(parameter)
                          || !signature.valueParameterIsVararg[parameter]
                else { return nil }
                return projectedNestedWriteLowerContext(
                    candidate: candidate, receiverType: receiverType, parameterIndex: parameter, ctx: ctx
                )
            }
            if contexts.count == candidates.count, let first = contexts.first,
               contexts.allSatisfy({ $0 == first }) {
                result[index] = first
            }
        }
        return result
    }

    /// Apply the same projected write authority as an explicitly qualified
    /// member when all supplied parameter types are already known. The
    /// contextual/omitted-argument paths retain their existing handling.
    func implicitProjectedMemberWriteDiagnostic(
        candidate: SymbolID,
        receiverType: TypeID,
        args: [CallArgument],
        argumentTypes: [TypeID],
        parameterMapping: [Int: Int],
        range: SourceRange,
        projectedNestedExpectedTypes: [Int: TypeID] = [:],
        ctx: TypeInferenceContext
    ) -> Diagnostic? {
        let sema = ctx.sema
        guard !args.isEmpty, args.count == argumentTypes.count,
              parameterMapping.count == args.count,
              implicitReceiverMayForbidProjectedWrite(receiverType, sema: sema),
              isRegularNominalScopeMember(candidate, ctx: ctx),
              let signature = sema.symbols.functionSignature(for: candidate),
              signature.classTypeParameterCount > 0,
              Set(parameterMapping.values).count == signature.parameterTypes.count,
              !argumentTypes.contains(sema.types.errorType),
              args.indices.allSatisfy({ index in
                  let argument = args[index]
                  guard !argument.isSpread else { return false }
                  switch ctx.ast.arena.expr(argument.expr) {
                  case .nameRef, .intLiteral, .longLiteral, .uintLiteral,
                       .ulongLiteral, .floatLiteral, .doubleLiteral,
                       .charLiteral, .stringLiteral, .boolLiteral, .nullLiteral:
                      return true
                  default:
                      if let expected = projectedNestedExpectedTypes[index],
                         let parameter = parameterMapping[index],
                         expected == projectedNestedWriteLowerContext(
                             candidate: candidate, receiverType: receiverType,
                             parameterIndex: parameter, ctx: ctx
                         ),
                         isInferableNestedCallExpr(argument.expr, ast: ctx.ast),
                         sema.bindings.exprType(for: argument.expr) == argumentTypes[index],
                         !typeContainsErrorType(argumentTypes[index], sema: sema) {
                          return true
                      }
                      return isBoundFixedReturnWriteInput(
                          argument.expr, type: argumentTypes[index], ctx: ctx
                      )
                  }
              }),
              let symbol = sema.symbols.symbol(candidate)
        else { return nil }
        return makeProjectionViolationDiagnostic(
            candidates: [candidate], receiverType: receiverType,
            calleeName: symbol.name, range: range,
            sema: sema, interner: ctx.interner,
            argumentTypes: argumentTypes, parameterMapping: parameterMapping
        )
    }

    func closedMemberInputApplicability(
        _ candidates: [SymbolID], args: [CallArgument], range: SourceRange, explicitTypeArgs: [TypeID],
        receiverType: TypeID, name: InternedString, ctx: TypeInferenceContext, locals: LocalBindings
    ) -> MemberApplicabilityScopeVerdict {
        let sema = ctx.sema
        let arityCompatible = candidates.filter { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
            return isCallableArityCompatible(signature: signature, argCount: args.count)
                && parameterMappingForCallArguments(args, in: signature, callRange: range, ctx: ctx) != nil
        }
        guard !arityCompatible.isEmpty else { return .inapplicable }
        guard arityCompatible.allSatisfy({ candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  signature.typeParameterSymbols.isEmpty,
                  signature.contextReceiverTypes.allSatisfy({ isClosedMemberInputType($0, sema: sema) }),
                  signature.parameterTypes.allSatisfy({ isClosedMemberInputType($0, sema: sema) }),
                  isClosedMemberInputType(signature.returnType, sema: sema),
                  let declaredReceiver = signature.receiverType
            else { return false }
            return isClosedMemberInputType(declaredReceiver, sema: sema)
        }) else { return .deferred }
        guard args.allSatisfy({ argument in
            guard let expression = ctx.ast.arena.expr(argument.expr) else { return false }
            switch expression {
            case .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral,
                 .floatLiteral, .doubleLiteral, .charLiteral, .stringLiteral,
                 .boolLiteral, .nullLiteral:
                return true
            case let .nameRef(name, _):
                guard let knownType = locals[name]?.type ?? sema.bindings.exprType(for: argument.expr)
                else { return false }
                return isClosedMemberInputType(knownType, sema: sema)
            case let .unaryExpr(op, operand, _):
                guard op == .unaryPlus || op == .unaryMinus else { return false }
                if case .intLiteral = ctx.ast.arena.expr(operand) { return true }
                return false
            default:
                return false
            }
        }) else { return .deferred }
        let checkpoint = ctx.sema.diagnostics.checkpoint()
        defer { ctx.sema.diagnostics.rollback(to: checkpoint) }
        var probeLocals = locals
        let prepared = prepareCallArguments(
            args: args, callRange: range, candidates: arityCompatible, explicitTypeArgs: explicitTypeArgs,
            receiverType: receiverType, ctx: ctx, locals: &probeLocals
        )
        guard !prepared.argTypes.contains(sema.types.errorType),
              prepared.argTypes.allSatisfy({ isClosedMemberInputType($0, sema: sema) }),
              !ctx.sema.diagnostics.diagnostics.dropFirst(checkpoint).contains(where: { $0.severity == .error })
        else { return .deferred }
        let resolved = resolveCallRespectingLambdaReturnType(
            candidates: arityCompatible, args: args, argTypes: prepared.argTypes,
            range: range,
            calleeName: name, explicitTypeArgs: explicitTypeArgs, expectedType: nil,
            implicitReceiverType: receiverType,
            lambdaLiteralIndices: prepared.lambdaLiteralIndices,
            inputOnlyLambdaIndices: prepared.inputOnlyLambdaIndices,
            blockedLambdaRefinement: prepared.blockedLambdaRefinement,
            hasUnresolvableImplicitLambdaParameter: prepared.hasUnresolvableImplicitLambdaParameter, ctx: ctx
        )
        if resolved.chosenCallee != nil || resolved.diagnostic?.code == "KSWIFTK-SEMA-0003" { return .applicable }
        let diagnosticCode = resolved.diagnostic?.code
        return diagnosticCode == "KSWIFTK-SEMA-0002" || diagnosticCode == "KSWIFTK-SEMA-0473"
            || diagnosticCode == "KSWIFTK-SEMA-0480"
            ? .inapplicable : .deferred
    }

    private func isClosedMemberInputType(_ type: TypeID, sema: SemaModule) -> Bool {
        var activeTypes: Set<TypeID> = []
        func isClosed(_ current: TypeID, depth: Int) -> Bool {
            guard depth < 64, activeTypes.insert(current).inserted else { return false }
            defer { activeTypes.remove(current) }
            switch sema.types.kind(of: current) {
            case .unit, .nullableUnit, .platformUnit, .nothing, .any, .stringStruct, .primitive:
                return true
            case let .classType(classType):
                guard sema.symbols.symbol(classType.classSymbol) != nil else { return false }
                return classType.args.allSatisfy { argument in
                    switch argument {
                    case let .invariant(inner), let .out(inner), let .in(inner):
                        return isClosed(inner, depth: depth + 1)
                    case .star:
                        return false
                    }
                }
            case let .functionType(functionType):
                return functionType.contextReceivers.allSatisfy { isClosed($0, depth: depth + 1) }
                    && (functionType.receiver.map { isClosed($0, depth: depth + 1) } ?? true)
                    && functionType.params.allSatisfy { isClosed($0, depth: depth + 1) }
                    && isClosed(functionType.returnType, depth: depth + 1)
                    && functionType.throws.allSatisfy { isClosed($0, depth: depth + 1) }
            case let .intersection(parts):
                return !parts.isEmpty && parts.allSatisfy { isClosed($0, depth: depth + 1) }
            case let .kClassType(kClassType):
                return isClosed(kClassType.argument, depth: depth + 1)
            default:
                return false
            }
        }
        return isClosed(type, depth: 0)
    }
}
