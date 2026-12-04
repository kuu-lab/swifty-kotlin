final class FlowBuilderInferenceSession {
    let expectedElementType: TypeID?
    let outerThisSymbol: SymbolID?
    var emittedTypes: [TypeID] = []

    init(expectedElementType: TypeID?, outerThisSymbol: SymbolID?) {
        self.expectedElementType = expectedElementType
        self.outerThisSymbol = outerThisSymbol
    }

    func elementType(types: TypeSystem) -> TypeID {
        switch LeanParser.flowBuilderElementPlan(
            preferred: expectedElementType, projection: nil, hasEmissions: !emittedTypes.isEmpty
        ) {
        case let .fixed(type): return type
        case .joinEmissions: return types.lub(emittedTypes)
        case .noEvidence: return types.anyType
        }
    }
}

extension CallTypeChecker {
    func flowBuilderEmitHasReceiverMember(ctx: TypeInferenceContext, locals: LocalBindings) -> Bool {
        let session = ctx.flowBuilderInference
        guard LeanParser.shouldLookupFlowBuilderEmit(
            hasSession: session != nil,
            hasReceiver: ctx.implicitReceiverType != nil,
            currentThis: locals[ctx.interner.intern("this")]?.symbol,
            outerThis: session?.outerThisSymbol
        ), let receiverType = ctx.implicitReceiverType else { return false }
        return !driver.helpers.collectMemberFunctionCandidates(
            named: ctx.interner.intern("emit"),
            receiverType: ctx.sema.types.makeNonNullable(receiverType),
            sema: ctx.sema,
            interner: ctx.interner
        ).isEmpty
    }

    func isFlowCollectorType(_ type: TypeID, ctx: TypeInferenceContext) -> Bool {
        guard let classType = resolveClassType(type, sema: ctx.sema),
              let symbol = ctx.sema.symbols.symbol(classType.classSymbol)
        else { return false }
        return symbol.fqName == [
            ctx.interner.intern("kotlinx"), ctx.interner.intern("coroutines"),
            ctx.interner.intern("flow"), ctx.interner.intern("FlowCollector"),
        ]
    }

    func flowBuilderElementEvidence(
        from type: TypeID?,
        explicit: TypeID? = nil,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let result = LeanParser.flowBuilderElementPlan(
            preferred: explicit, projection: flowBuilderProjection(type, ctx: ctx), hasEmissions: false
        )
        guard case let .fixed(type) = result else { return nil }
        return type
    }

    private func flowBuilderProjection(_ type: TypeID?, ctx: TypeInferenceContext) -> TypeArg? {
        guard let type,
              case let .classType(classType) = ctx.sema.types.kind(of: type),
              let symbol = ctx.sema.symbols.symbol(classType.classSymbol),
              symbol.fqName == ["kotlinx", "coroutines", "flow", "Flow"].map(ctx.interner.intern)
        else { return nil }
        return classType.args.first
    }

    func recordFlowBuilderEmission(_ type: TypeID, range: SourceRange?, ctx: TypeInferenceContext) {
        guard let session = ctx.flowBuilderInference,
              type != ctx.sema.types.errorType
        else { return }
        session.emittedTypes.append(type)
        if let expectedType = session.expectedElementType {
            driver.emitSubtypeConstraint(
                left: type, right: expectedType, range: range,
                solver: ConstraintSolver(), sema: ctx.sema,
                diagnostics: ctx.sema.diagnostics,
                diagnosticCode: "KSWIFTK-SEMA-0473",
                failureMessage: "Argument type mismatch."
            )
        }
    }

    func recordFlowBuilderEmitAll(_ id: ExprID, args: [CallArgument], ctx: TypeInferenceContext) {
        guard ctx.flowBuilderInference != nil,
              let binding = ctx.sema.bindings.callBinding(for: id),
              let symbol = ctx.sema.symbols.symbol(binding.chosenCallee),
              symbol.fqName == ["kotlinx", "coroutines", "flow", "emitAll"].map(ctx.interner.intern),
              ctx.sema.symbols.functionSignature(for: symbol.id)?.receiverType == nil,
              let argumentIndex = binding.parameterMapping.first(where: { $0.value == 0 })?.key,
              args.indices.contains(argumentIndex),
              let elementType = flowBuilderElementEvidence(
                  from: ctx.sema.bindings.exprType(for: args[argumentIndex].expr), ctx: ctx
              )
        else { return }
        recordFlowBuilderEmission(elementType, range: ctx.ast.arena.exprRange(id), ctx: ctx)
    }
}
