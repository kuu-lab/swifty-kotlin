extension CallTypeChecker {
    func isLambdaLiteralArg(_ exprID: ExprID, ast: ASTModule) -> Bool {
        guard let argExpr = ast.arena.expr(exprID) else { return false }
        if case .lambdaLiteral = argExpr { return true }
        return false
    }

    func isLambdaOrCallableRefArg(_ exprID: ExprID, ast: ASTModule) -> Bool {
        guard let argExpr = ast.arena.expr(exprID) else { return false }
        switch argExpr {
        case .lambdaLiteral, .callableRef:
            return true
        default:
            return false
        }
    }

    func shouldUseBuiltinFlowFactorySpecialHandling(
        calleeName: InternedString,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> Bool {
        if locals[calleeName] != nil {
            return false
        }
        let visibleCandidates = ctx.cachedScopeLookup(calleeName)
        if visibleCandidates.isEmpty {
            return true
        }
        let hasRealCandidate = visibleCandidates.contains { candidate in
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function
            else {
                return false
            }
            return !symbol.flags.contains(.synthetic)
        }
        return !hasRealCandidate
    }

    func markSourceBackedCoroutineLauncherArguments(
        _ chosen: SymbolID,
        args: [CallArgument],
        ctx: TypeInferenceContext
    ) {
        guard !args.isEmpty, let symbol = ctx.sema.symbols.symbol(chosen) else { return }
        let interner = ctx.interner
        func word(_ string: InternedString) -> UInt64 {
            UInt64(UInt32(bitPattern: string.rawValue)) + 1
        }
        let file = ctx.sema.symbols.sourceFileID(for: chosen) ?? symbol.declSite?.start.file
        let fileBundledStdlib = file.flatMap {
            ctx.visibilityChecker.sourceManager?.origin(of: $0)?.isBundledStdlib
        } == true
        let kindIsFunction = symbol.kind == .function
        let sourceBacked = ctx.sema.symbols.isSourceBackedSymbol(chosen)
        let importedStdlib = ctx.sema.symbols.isImportedStdlibSymbol(chosen)
        let channelFlowName = interner.intern("channelFlow")
        let callbackFlowName = interner.intern("callbackFlow")
        let runTestName = interner.intern("runTest")
        let originPassed = file != nil ? fileBundledStdlib : importedStdlib
        let linkChecked = symbol.name == channelFlowName || symbol.name == callbackFlowName
            || symbol.name == runTestName
        // The link query can trigger the lazy imported-metadata loader, so it
        // stays behind the same gates the decision table applies before the
        // link is consulted.
        let externalLink: LeanBindings.CoroutineLauncherLambda.LauncherLink
        if linkChecked && kindIsFunction && sourceBacked && originPassed {
            switch ctx.sema.symbols.externalLinkName(for: chosen) {
            case nil: externalLink = .none
            case "kk_channel_flow_create": externalLink = .channelFlowCreate
            case "kk_callback_flow_create": externalLink = .callbackFlowCreate
            case "kk_test_run_blocking": externalLink = .testRunBlocking
            default: externalLink = .other
            }
        } else {
            externalLink = .none
        }
        let fqName = symbol.fqName
        func component(_ index: Int) -> UInt64 {
            index < fqName.count ? word(fqName[index]) : 0
        }
        let rows = args.map { argument in
            CoroutineLauncherLambdaInput(
                symbolName: word(symbol.name),
                kindIsFunction: kindIsFunction,
                sourceBacked: sourceBacked,
                hasFile: file != nil,
                fileBundledStdlib: fileBundledStdlib,
                importedStdlib: importedStdlib,
                externalLink: externalLink,
                fqLength: UInt64(fqName.count),
                fq0: component(0),
                fq1: component(1),
                fq2: component(2),
                fq3: component(3),
                kotlinX: word(interner.intern("kotlinx")),
                coroutines: word(interner.intern("coroutines")),
                flowPackage: word(interner.intern("flow")),
                channelsPackage: word(interner.intern("channels")),
                testPackage: word(interner.intern("test")),
                channelFlowName: word(channelFlowName),
                callbackFlowName: word(callbackFlowName),
                produceName: word(interner.intern("produce")),
                actorName: word(interner.intern("actor")),
                runTestName: word(runTestName),
                argIsLambdaLiteral: isLambdaLiteralArg(argument.expr, ast: ctx.ast)
            )
        }
        let results = requireLeanResult(LeanParser.coroutineLauncherLambdaMarks(rows))
        for (argument, result) in zip(args, results) where result.mark {
            ctx.sema.bindings.markCoroutineLauncherLambdaExpr(argument.expr)
        }
    }

    func isShadowedByNonSyntheticSymbol(
        _ name: InternedString,
        locals: LocalBindings,
        ctx: TypeInferenceContext,
        argumentCount: Int? = nil
    ) -> Bool {
        if locals[name] != nil { return true }
        return ctx.cachedScopeLookup(name).contains { candidate in
            guard let sym = ctx.cachedSymbol(candidate) else { return false }
            if let argumentCount {
                guard sym.kind == .function,
                      let signature = ctx.sema.symbols.functionSignature(for: candidate),
                      signature.receiverType == nil,
                      signature.parameterTypes.count == argumentCount
                else {
                    return false
                }
            }
            return !sym.flags.contains(.synthetic)
        }
    }



    func syntheticAtomicArrayClassSymbol(
        _ name: InternedString,
        className: String,
        ctx: TypeInferenceContext
    ) -> SymbolID? {
        let interner = ctx.interner
        let kotlin = interner.intern("kotlin")
        let concurrent = interner.intern("concurrent")
        let atomics = interner.intern("atomics")
        let classNameStr = interner.intern(className)
        let legacyFQ = [kotlin, concurrent, classNameStr]
        let atomicsFQ = [kotlin, concurrent, atomics, classNameStr]
        return ctx.cachedScopeLookup(name).first { candidate in
            guard let sym = ctx.cachedSymbol(candidate),
                  sym.kind == .class,
                  sym.flags.contains(.synthetic)
            else { return false }
            return sym.fqName == legacyFQ || sym.fqName == atomicsFQ
        }
    }

    func hasSourceBackedAtomicArrayFactory(
        _ name: InternedString,
        className: String,
        argumentCount: Int,
        ctx: TypeInferenceContext
    ) -> Bool {
        let interner = ctx.interner
        let kotlin = interner.intern("kotlin")
        let concurrent = interner.intern("concurrent")
        let classNameString = interner.intern(className)
        let expectedFQName = [kotlin, concurrent, interner.intern("atomics"), classNameString]
        return ctx.cachedScopeLookup(name).contains { candidate in
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  ctx.sema.symbols.isSourceBackedSymbol(candidate),
                  symbol.fqName == expectedFQName,
                  let signature = ctx.sema.symbols.functionSignature(for: candidate),
                  signature.receiverType == nil,
                  signature.parameterTypes.count == argumentCount
            else {
                return false
            }
            return true
        }
    }

    func sourceOrSyntheticStdlibFunctionSymbol(
        _ name: InternedString,
        fqComponents: [String],
        ctx: TypeInferenceContext
    ) -> SymbolID? {
        let internedFQ = fqComponents.map { ctx.interner.intern($0) }
        var stdlibSymbol: SymbolID?
        for candidate in ctx.cachedScopeLookup(name) {
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function
            else {
                continue
            }
            if symbol.fqName == internedFQ {
                if symbol.flags.contains(.synthetic) {
                    return candidate
                }
                stdlibSymbol = stdlibSymbol ?? candidate
                continue
            }
            if !symbol.flags.contains(.synthetic) {
                return nil
            }
        }
        return stdlibSymbol
    }

    func qualifiedCalleePath(for exprID: ExprID, ast: ASTModule) -> [InternedString]? {
        guard let expr = ast.arena.expr(exprID) else {
            return nil
        }
        switch expr {
        case let .nameRef(name, _):
            return [name]
        case let .memberCall(receiver, member, _, _, _):
            guard let receiverPath = qualifiedCalleePath(for: receiver, ast: ast) else {
                return nil
            }
            return receiverPath + [member]
        case let .callableRef(receiver, member, _):
            // `(D::f)(d)` invokes a callable-reference *value*; it is not the
            // static call `D.f(d)`, so a receiver-qualified reference must not
            // contribute a callee path (it would collect `D.f` as a candidate
            // and reject the dispatch-receiver argument by arity).
            if receiver != nil { return nil }
            return [member]
        default:
            return nil
        }
    }

    func isQualifiedNamespacePath(for exprID: ExprID, ast: ASTModule) -> Bool {
        guard let expr = ast.arena.expr(exprID) else {
            return false
        }
        switch expr {
        case .nameRef:
            return true
        case let .memberCall(receiver, _, _, args, _):
            return args.isEmpty
                && !ast.arena.isExplicitCall(exprID)
                && isQualifiedNamespacePath(for: receiver, ast: ast)
        default:
            return false
        }
    }
}
