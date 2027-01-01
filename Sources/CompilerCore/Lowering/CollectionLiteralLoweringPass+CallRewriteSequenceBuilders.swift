extension CollectionLiteralConstructionLoweringPass {
    func rewriteSequenceBuilderCall(
        symbol: SymbolID?,
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        thrownResult: KIRExprID?,
        module: KIRModule,
        ctx: KIRContext,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        let callKind: LeanSequenceBuilderCallRewritePlanner.CallKind
        switch callee {
        case lookup.kkSequenceBuilderBuildName: callKind = .sequenceBuild
        case lookup.kkIteratorBuilderBuildName: callKind = .iteratorBuild
        case lookup.yieldName: callKind = .sequenceYield
        case lookup.yieldAllName: callKind = .sequenceYieldAll
        default: return false
        }

        let symbolInfo = symbol.flatMap { ctx.sema?.symbols.symbol($0) }
        let signature = symbol.flatMap { ctx.sema?.symbols.functionSignature(for: $0) }
        let expectedFQName: [InternedString]
        switch callKind {
        case .sequenceYield, .sequenceYieldAll:
            expectedFQName = [
                ctx.interner.intern("kotlin"),
                ctx.interner.intern("sequences"),
                ctx.interner.intern("SequenceScope"),
                callee,
            ]
        case .other, .sequenceBuild, .iteratorBuild:
            expectedFQName = []
        }

        let valueBoxPlan: BoxingPlan?
        if callKind == .sequenceYield,
           arguments.count == 2,
           let valueArg = arguments.last,
           let types = ctx.sema?.types,
           let argType = module.arena.exprType(valueArg)
        {
            valueBoxPlan = primitiveBoxingPlan(
                for: argType,
                types: types,
                symbols: ctx.sema?.symbols,
                interner: ctx.interner
            )
        } else {
            valueBoxPlan = nil
        }

        let plan = LeanSequenceBuilderCallRewritePlanner.plan(.init(
            callKind: callKind,
            argumentCount: arguments.count,
            actualFQName: symbolInfo?.fqName ?? [],
            expectedFQName: expectedFQName,
            isSuspend: signature?.isSuspend == true,
            canBoxYieldValue: valueBoxPlan != nil
        ))

        switch plan.action {
        case .markSequenceBuild:
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return false
        case .markIteratorBuild:
            if let result { state.iteratorBuilderExprIDs.insert(result.rawValue) }
            return false
        case .sequenceYield:
            guard arguments.count == 2, let valueArg = arguments.last else { return false }
            let builderArg = arguments[0]
            let storedValue: KIRExprID
            if plan.boxYieldValue {
                guard let valueBoxPlan,
                      let types = ctx.sema?.types,
                      let argType = module.arena.exprType(valueArg)
                else {
                    preconditionFailure("Lean sequence builder plan requested boxing without a box callee")
                }
                let boxedResult = module.arena.appendTemporary(type: types.anyType)
                emitBoxCallWithValueClassTag(
                    boxPlan: valueBoxPlan,
                    value: valueArg,
                    rawSourceKind: types.kind(of: argType),
                    result: boxedResult,
                    resultType: types.anyType,
                    types: types,
                    symbols: ctx.sema?.symbols,
                    interner: ctx.interner,
                    arena: module.arena,
                    sema: ctx.sema,
                    cache: ctx.nominalDispatchCache,
                    into: &loweredBody
                )
                storedValue = boxedResult
            } else {
                storedValue = valueArg
            }
            loweredBody.append(.call(
                callee: lookup.kkSequenceBuilderYieldName,
                arguments: [builderArg, storedValue],
                result: result,
                canThrow: false
            ))
            return true
        case .sequenceYieldAll:
            guard arguments.count == 2 else { return false }
            loweredBody.append(.call(
                callee: lookup.kkSequenceBuilderYieldAllName,
                arguments: arguments,
                result: result,
                canThrow: plan.canThrow,
                thrownResult: plan.canThrow ? thrownResult : nil
            ))
            return true
        case .none:
            return false
        }
    }
}
