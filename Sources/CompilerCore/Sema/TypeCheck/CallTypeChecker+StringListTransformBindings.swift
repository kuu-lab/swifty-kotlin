extension CallTypeChecker {
    func tryBindStringWindowedTransform(
        _ request: MemberCallInferenceRequest,
        plan: StringHOFPlan,
        explicitType: TypeID?,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = request.sema
        let interner = request.interner
        let args = request.args
        let ast = request.ast
        let ctx = request.ctx
        guard let lambdaArgIndex = args.indices.first(where: { index in
            ast.arena.expr(args[index].expr)?.isLambdaOrCallableRef == true
        }) else {
            return nil
        }
        let scalarArgIndices = args.indices.filter { $0 != lambdaArgIndex }
        guard (1...3).contains(scalarArgIndices.count) else {
            return nil
        }
        let knownNames = request.knownNames
        func labeledScalar(_ name: InternedString) -> Int? {
            scalarArgIndices.first { index in
                guard let label = args[index].label else { return false }
                return label == name
            }
        }
        var sizeArgIndex = labeledScalar(knownNames.size)
        var stepArgIndex = labeledScalar(knownNames.step)
        var partialArgIndex = labeledScalar(interner.intern("partialWindows"))
        var assigned = Set<Int>()
        if let sizeArgIndex { assigned.insert(sizeArgIndex) }
        if let stepArgIndex { assigned.insert(stepArgIndex) }
        if let partialArgIndex { assigned.insert(partialArgIndex) }
        var unlabeled = scalarArgIndices.filter { !assigned.contains($0) }
        func takeUnlabeled() -> Int? {
            guard !unlabeled.isEmpty else { return nil }
            return unlabeled.removeFirst()
        }
        if sizeArgIndex == nil {
            sizeArgIndex = takeUnlabeled()
        }
        if stepArgIndex == nil {
            stepArgIndex = takeUnlabeled()
        }
        if partialArgIndex == nil {
            partialArgIndex = takeUnlabeled()
        }
        guard let sizeArgIndex, unlabeled.isEmpty else {
            return nil
        }
        if plan.invalidTransformTypeArguments {
            sema.bindings.bindExprType(request.id, type: sema.types.anyType)
            return sema.types.anyType
        }
        let lambdaExpectedType = stringHOFLambdaExpectedType(plan, explicitType: explicitType, sema: sema)
        _ = driver.inferExpr(args[sizeArgIndex].expr, ctx: ctx, locals: &locals, expectedType: sema.types.intType)
        if let stepArgIndex {
            _ = driver.inferExpr(args[stepArgIndex].expr, ctx: ctx, locals: &locals, expectedType: sema.types.intType)
        }
        if let partialArgIndex {
            _ = driver.inferExpr(args[partialArgIndex].expr, ctx: ctx, locals: &locals, expectedType: sema.types.booleanType)
        }
        sema.bindings.markCollectionHOFLambdaExpr(args[lambdaArgIndex].expr)
        _ = driver.inferExpr(args[lambdaArgIndex].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
        let bodyType = plan.resultElement(
            body: inferredLambdaReturnType(argExpr: args[lambdaArgIndex].expr, ast: ast, sema: sema),
            explicitType: explicitType,
            types: sema.types
        ) ?? sema.types.anyType
        guard let chosen = sema.symbols.lookupAll(fqName: [
            interner.intern("kotlin"),
            interner.intern("text"),
            plan.result == .list ? interner.intern("kswiftkWindowedTransform") : request.calleeName,
        ]).first(where: { candidate in
            isSourceBackedStringWindowChunkTransformCandidate(
                candidate,
                parameterCount: 4,
                sema: sema
            )
        }) else {
            return nil
        }
        var parameterMapping: [Int: Int] = [
            sizeArgIndex: 0,
            lambdaArgIndex: 3,
        ]
        if let stepArgIndex {
            parameterMapping[stepArgIndex] = 1
        }
        if let partialArgIndex {
            parameterMapping[partialArgIndex] = 2
        }
        sema.bindings.bindCall(
            request.id,
            binding: CallBinding(
                chosenCallee: chosen,
                substitutedTypeArguments: [bodyType],
                parameterMapping: parameterMapping
            )
        )
        sema.bindings.bindCallableTarget(request.id, target: .symbol(chosen))
        return bindStringHOFResult(request, result: plan.result, element: bodyType)
    }

    private func isSourceBackedStringWindowChunkTransformCandidate(
        _ candidate: SymbolID,
        parameterCount: Int,
        sema: SemaModule
    ) -> Bool {
        guard let symbol = sema.symbols.symbol(candidate),
              symbol.kind == .function,
              sema.symbols.isSourceBackedSymbol(candidate),
              let signature = sema.symbols.functionSignature(for: candidate)
        else {
            return false
        }
        return signature.parameterTypes.count == parameterCount
    }
}
