import RuntimeABI

extension InlineLoweringPass {
    func expandNestedBodylessInlineCalls(
        index: InlineExpansionIndex,
        module: KIRModule,
        ctx: KIRContext,
        unitType: TypeID?
    ) {
        guard !index.bodylessInlineSymbols.isEmpty else { return }
        let roots = index.snapshotOrderedBodies(interner: ctx.interner).map(\.symbol)

        let order = requireLeanResult(LeanParser.inlineSnapshotSchedule(roots: roots) { [self] symbol in
            guard let original = index.originalBodies[symbol] else { return [] }
            var dependencies: [SymbolID: Bool] = [:]
            var bodyIndex: InlineCallerBodyIndex?
            func getBodyIndex() -> InlineCallerBodyIndex {
                if let bodyIndex { return bodyIndex }
                let index = InlineCallerBodyIndex(body: original.body, stats: stats)
                bodyIndex = index
                return index
            }
            for instruction in original.body {
                guard case let .call(callSymbol, callee, arguments, _, _, _, _, _) = instruction else {
                    continue
                }
                if let target = index.inlineTarget(
                    callSymbol: callSymbol, callee: callee,
                    inlineFunctionsByName: index.inlineFunctionsByName
                ) {
                    dependencies[target.symbol] = index.isBodyless(target.symbol)
                }
                for argument in arguments {
                    if let lambda = resolveLambdaFunction(
                        argExpr: argument, arena: module.arena,
                        allFunctionsBySymbol: index.allFunctionsBySymbol,
                        callerBodyIndex: getBodyIndex()
                    ), dependencies[lambda.symbol] == nil {
                        dependencies[lambda.symbol] = false
                    }
                }
            }
            return dependencies.compactMap { symbol, isBodylessCall in
                index.originalBodies[symbol].map { (body: $0, isBodylessCall: isBodylessCall) }
            }.sorted {
                InlineExpansionIndex.snapshotExpansionOrder($0.body, $1.body, interner: ctx.interner)
            }.map { ($0.body.symbol, $0.isBodylessCall) }
        })

        for symbol in order {
            guard let original = index.originalBodies[symbol] else { continue }
            let expanded = inlineTransform(
                function: original,
                index: index,
                inlineFunctionsByName: index.inlineFunctionsByName,
                module: module,
                ctx: ctx,
                unitType: unitType,
                preserveNonLocalReturns: true
            )
            index.recordExpansion(of: symbol, to: expanded)
        }
    }

    func diagnoseMandatoryInlineResidue(
        module: KIRModule,
        index: InlineExpansionIndex,
        ctx: KIRContext
    ) {
        // No mandatory residue can bind to a bodyless declaration when none
        // exist. With bodyless symbols, retain the authoritative per-call test.
        guard !index.bodylessInlineSymbols.isEmpty else { return }
        let byName = index.inlineFunctionsByName
        // Recursion only selects the diagnostic's cause; successful expansion
        // (and symbol-unknown residue) needs no second call graph/SCC pass.
        var recursive: Set<SymbolID>?
        func isRecursive(_ symbol: SymbolID) -> Bool {
            if let recursive { return recursive.contains(symbol) }
            let computed = index.recursiveBodylessCallees()
            recursive = computed
            return computed.contains(symbol)
        }
        for decl in module.arena.declarations {
            guard case let .function(function) = decl else {
                continue
            }
            for (offset, instruction) in function.body.enumerated() {
                guard case let .call(callSymbol, callee, _, _, _, _, _, _) = instruction,
                      index.isMandatoryExpansionCall(
                          callSymbol: callSymbol,
                          callee: callee,
                          inlineFunctionsByName: byName,
                          interner: ctx.interner,
                          externalLinkName: { ctx.sema?.symbols.externalLinkName(for: $0) }
                      )
                else {
                    continue
                }
                // The reified enum intrinsic is specialized by the next pass,
                // after tokens have propagated through every inline expansion.
                if let callSymbol,
                   ctx.sema?.wellKnownSymbols.enumIntrinsic(for: callSymbol) == .enumValues {
                    continue
                }
                let calleeName = ctx.interner.resolve(callee)
                let callerName = ctx.interner.resolve(function.name)
                let cause: String = if let callSymbol, isRecursive(callSymbol) {
                    "the callee is recursive, so inline expansion cannot terminate"
                } else {
                    "inline expansion reached its limit"
                }
                ctx.diagnostics.error(
                    "KSWIFTK-INL-0001",
                    "call to '\(calleeName)' in '\(callerName)' was not expanded: \(cause); "
                        + "the callee has no emitted body",
                    range: (offset < function.instructionLocations.count
                            ? function.instructionLocations[offset] : nil) ?? function.sourceRange
                )
            }
        }
    }

    func inlineTransform(
        function: KIRFunction,
        index: InlineExpansionIndex,
        inlineFunctionsByName: [InternedString: [SymbolID]],
        module: KIRModule,
        ctx: KIRContext,
        unitType: TypeID?,
        expansionLimits: InlineExpansionBudget.Limits = .init(),
        preserveNonLocalReturns: Bool = false
    ) -> KIRFunction {
        // `inlineTransform` is also used directly by snapshot preparation and
        // focused lowering tests, so its callable lookup must not depend on
        // `run` having initialized this cache first.
        if functionInvokeCallees.isEmpty {
            functionInvokeCallees = Set(RuntimeFunctionInvocation.all.map { ctx.interner.intern($0.spec.name) })
        }
        var updated = function
        var body = function.body
        var locations = function.instructionLocations
        let budget = InlineExpansionBudget(arena: module.arena, limits: expansionLimits)
        if function.isInline { budget.inlineSymbols.insert(function.symbol) }
        var pending: [Int: InlinePendingCall] = [:]
        for (offset, instruction) in body.enumerated() {
            if case .call = instruction {
                pending[offset] = InlinePendingCall(ancestry: [function.symbol])
            }
        }
        while !pending.isEmpty, budget.consumeWork(body.count, arena: module.arena) {
            let expansion = expandInlineCalls(
                in: body,
                callerLocations: locations,
                function: function,
                index: index,
                inlineFunctionsByName: inlineFunctionsByName,
                module: module,
                ctx: ctx,
                unitType: unitType,
                pending: pending,
                budget: budget)
            body = expansion.body
            locations = expansion.locations
            pending = expansion.pending
            if !expansion.didExpand {
                break
            }
        }

        body = KIRExternalLoopJump.resolvingTargets(in: body)

        if !preserveNonLocalReturns {
            if function.isInline, body.contains(where: {
                if case .beginNonLocalReturnScope = $0 { return true }
                return false
            }) {
                module.inlineBodiesBeforeFinallyLowering[function.symbol] = body
            }
            let bareConstructorReturnValue: KIRExprID? = if ctx.sema?.symbols.symbol(function.symbol)?.kind == .constructor,
                                                             let receiver = function.params.first
            {
                // Constructor calls return the allocated instance even though
                // Kotlin's source-level bare return carries no value.
                module.arena.appendExpr(.symbolRef(receiver.symbol), type: receiver.type)
            } else {
                nil
            }
            let resolved = resolveNonLocalReturnScopes(
                body, locations: locations, arena: module.arena,
                unitType: unitType, returnType: function.returnType,
                bareReturnValue: bareConstructorReturnValue
            )
            body = resolved.body
            locations = resolved.locations
        }
        updated.replaceBody(body, locations: locations)
        if updated.body.isEmpty {
            updated.replaceBody([.returnUnit], locations: [nil])
        }
        return updated
    }
}
