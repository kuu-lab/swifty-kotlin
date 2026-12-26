extension JVMProgramBuilder {
    func coroutineIntrinsics() -> [JVMFunction] {
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let block = JVMValue(slot: 0, type: .reference("kotlin/jvm/functions/Function1", nullable: false))
        let completion = JVMValue(slot: 1, type: .reference("kotlin/coroutines/Continuation", nullable: false))
        let invoke = JVMForeignMethod(owner: "kotlin/jvm/functions/Function1", name: "invoke", descriptor: "(Ljava/lang/Object;)Ljava/lang/Object;", parameters: [object], result: object, isStatic: false, isInterface: true, isAbstract: true)
        var functions: [JVMFunction] = []
        if needsSuspendCoroutine {
            let safe = JVMValue(slot: 2, type: .reference("kotlin/coroutines/SafeContinuation", nullable: false))
            let argument = JVMValue(slot: 3, type: object), returned = JVMValue(slot: 4, type: object)
            let ctor = JVMForeignMethod(owner: "kotlin/coroutines/SafeContinuation", name: "<init>", descriptor: "(Lkotlin/coroutines/Continuation;)V", parameters: [completion.type], result: safe.type, isStatic: false, isInterface: false, isAbstract: false)
            let get = JVMForeignMethod(owner: ctor.owner, name: "getOrThrow", descriptor: "()Ljava/lang/Object;", parameters: [], result: object, isStatic: false, isInterface: false, isAbstract: false)
            functions.append(rawFunction(coroutineIntrinsicOwner, name: "$suspendCoroutine", parameters: [block.type, completion.type], result: object, access: 0x1009, locals: [block, completion, safe, argument, returned], instructions: [.allocate(ctor.owner, safe), .foreignCall(ctor, receiver: safe, arguments: [completion], result: nil), .copy(safe, argument), .foreignCall(invoke, receiver: block, arguments: [argument], result: nil), .foreignCall(get, receiver: safe, arguments: [], result: returned), .returnValue(returned)]))
        }
        if needsSuspendCoroutineUninterceptedOrReturn {
            let argument = JVMValue(slot: 2, type: object), returned = JVMValue(slot: 3, type: object)
            functions.append(rawFunction(coroutineIntrinsicOwner, name: "$suspendCoroutineUninterceptedOrReturn", parameters: [block.type, completion.type], result: object, access: 0x1009, locals: [block, completion, argument, returned], instructions: [.copy(completion, argument), .foreignCall(invoke, receiver: block, arguments: [argument], result: returned), .returnValue(returned)]))
        }
        return functions
    }
}

extension JVMFunctionBuilder {
    func coroutineCall(_ symbol: SemanticSymbol, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        let name = symbol.fqName.map(context.interner.resolve)
        let isSuspendCoroutine = name == ["kotlin", "coroutines", "suspendCoroutine"]
            || context.options.stdlibOnly && name == ["kotlin", "jvm", "internal", "__jvmSuspendCoroutine"]
        let isSuspendCoroutineUninterceptedOrReturn = name == ["kotlin", "coroutines", "intrinsics", "suspendCoroutineUninterceptedOrReturn"]
            || context.options.stdlibOnly && name == ["kotlin", "jvm", "internal", "__jvmSuspendCoroutineUninterceptedOrReturn"]
        guard args.count == 1, isSuspendCoroutine || isSuspendCoroutineUninterceptedOrReturn else { return nil }
        let callback = try requireValue(args[0].expr)
        if isSuspendCoroutine { program.needsSuspendCoroutine = true }
        if isSuspendCoroutineUninterceptedOrReturn { program.needsSuspendCoroutineUninterceptedOrReturn = true }
        var method = JVMForeignMethod(owner: program.coroutineIntrinsicOwner, name: isSuspendCoroutine ? "$suspendCoroutine" : "$suspendCoroutineUninterceptedOrReturn", descriptor: "(" + callback.type.descriptor + ")Ljava/lang/Object;", parameters: [callback.type], result: .reference("java/lang/Object", nullable: true), isStatic: true, isInterface: false, isAbstract: false)
        method.isSuspend = true
        let result = try program.expressionType(id), returned = result == .unit ? nil : try value(result)
        instructions.append(.foreignCall(method, receiver: nil, arguments: [callback], result: returned))
        return JVMIntrinsicResult(value: returned)
    }
    func coroutineMember(_ receiver: ExprID, name: String, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let continuation: JVMValueType = .reference("kotlin/coroutines/Continuation", nullable: false)
        let signature = functionType(receiver)
        let callee = program.sema.bindings.callBinding(for: id)
            .flatMap { program.sema.symbols.symbol($0.chosenCallee) }
        let declaredExtension = callee.flatMap { symbol -> SemanticSymbol? in
            let path = symbol.fqName
            guard path.count == 3,
                  path[0] == context.interner.intern("kotlin"),
                  path[1] == context.interner.intern("coroutines"),
                  symbol.declSite.map({ context.sourceManager.origin(of: $0.start.file) != .user }) != false,
                  program.sema.symbols.functionSignature(for: symbol.id)?.receiverType != nil
            else { return nil }
            return symbol
        }
        // An import alias is syntax, not an intrinsic name. Use the selected
        // coroutine extension's declaration when there is one.
        let memberName = declaredExtension.map { context.interner.resolve($0.name) } ?? name
        let createCoroutineCalleeValid = callee.map { symbol in
            symbol.fqName.map(context.interner.resolve) == ["kotlin", "coroutines", "createCoroutine"]
                && symbol.declSite.map({ context.sourceManager.origin(of: $0.start.file) != .user }) == true
        } ?? false
        func nominal(_ id: TypeID, _ target: String, visited: Set<SymbolID> = []) -> Bool {
            switch program.sema.types.kind(of: id) {
            case let .classType(t):
                guard !visited.contains(t.classSymbol) else { return false }
                if (try? program.className(t.classSymbol)) == target { return true }
                return program.sema.symbols.directSupertypes(for: t.classSymbol).contains { nominal(program.sema.types.make(.classType(ClassType(classSymbol: $0))), target, visited: visited.union([t.classSymbol])) }
            case let .typeParam(t):
                guard !visited.contains(t.symbol) else { return false }
                return program.sema.symbols.typeParameterUpperBounds(for: t.symbol).contains { nominal($0, target, visited: visited.union([t.symbol])) }
            default: return false
            }
        }
        let semantic = program.sema.bindings.exprType(for: receiver)
        let decision = requireLeanResult(LeanJVMCoroutineMemberPlan.decision(
            memberName: memberName,
            argumentCount: args.count,
            hasSuspendFunctionType: signature?.isSuspend == true,
            suspendFunctionHasReceiver: signature?.receiver != nil,
            createCoroutineCalleeValid: createCoroutineCalleeValid,
            isContinuationReceiver: semantic.map { nominal($0, "kotlin/coroutines/Continuation") } ?? false,
            isResultReceiver: semantic.map { nominal($0, "kotlin/Result") } ?? false
        ))

        var source: JVMValue?
        var evaluatedArguments: [JVMValue] = []
        if decision.evaluateReceiver { source = try requireValue(receiver) }
        switch decision.argumentEvaluation {
        case .none:
            break
        case .allSupplied:
            for arg in args { evaluatedArguments.append(try requireValue(arg.expr)) }
        case .single:
            if let argument = args.first { evaluatedArguments.append(try requireValue(argument.expr)) }
        }

        switch decision.lowering {
        case .passThrough:
            return nil
        case .startCoroutine, .createCoroutine, .unsupportedSuspendFunctionArity:
            guard let signature, let source else { throw fail("Lean selected an invalid JVM coroutine member lowering.", id) }
            var values = [source]
            values.append(contentsOf: evaluatedArguments)
            guard decision.lowering != .unsupportedSuspendFunctionArity,
                  values.count == (signature.receiver == nil ? 2 : 3)
            else { throw fail("Unsupported \(name) arguments.", id) }
            let parameters: [JVMValueType] = [.reference("kotlin/jvm/functions/Function" + String(signature.receiver == nil ? 1 : 2), nullable: false)] + (signature.receiver == nil ? [] : [object]) + [continuation]
            let result: JVMValueType = decision.lowering == .createCoroutine ? continuation : .unit
            return JVMIntrinsicResult(value: try jdkCall("kotlin/coroutines/ContinuationKt", memberName, parameters, result, arguments: values))
        case .continuationContext:
            guard let source else { throw fail("Lean selected an invalid JVM coroutine member lowering.", id) }
            return JVMIntrinsicResult(value: try jdkCall(continuation.referenceName!, "getContext", [], .reference("kotlin/coroutines/CoroutineContext", nullable: false), receiver: source, interface: true))
        case .continuationResume, .continuationResumeWithException:
            guard let source, evaluatedArguments.count == 1, let argument = evaluatedArguments.first
            else { throw fail("Lean selected an invalid JVM coroutine member lowering.", id) }
            let result = try decision.lowering == .continuationResumeWithException ? jdkCall("kotlin/ResultKt", "createFailure", [.reference("java/lang/Throwable", nullable: false)], object, arguments: [argument])! : convert(argument, to: object)
            return JVMIntrinsicResult(value: try jdkCall(continuation.referenceName!, "resumeWith", [object], .unit, receiver: source, arguments: [result], interface: true))
        case .resultGetOrThrow:
            guard let source else { throw fail("Lean selected an invalid JVM coroutine member lowering.", id) }
            _ = try jdkCall("kotlin/ResultKt", "throwOnFailure", [object], .unit, arguments: [source])
            if try program.expressionType(id) == .unit { return JVMIntrinsicResult(value: nil) }
            return JVMIntrinsicResult(value: try convert(source, to: program.expressionType(id)))
        case .resultIsSuccess, .resultIsFailure:
            guard let source else { throw fail("Lean selected an invalid JVM coroutine member lowering.", id) }
            let check = try value(.boolean)
            instructions.append(.instanceOf(source, "kotlin/Result$Failure", check))
            if decision.lowering == .resultIsSuccess { instructions.append(.unary(.not, check, check)) }
            return JVMIntrinsicResult(value: check)
        case .resultExceptionOrNull:
            guard let source else { throw fail("Lean selected an invalid JVM coroutine member lowering.", id) }
            let check = try value(.boolean), result = try value(.reference("java/lang/Throwable", nullable: true)), no = label(), end = label()
            instructions.append(.instanceOf(source, "kotlin/Result$Failure", check)); instructions.append(.jumpIfFalse(check, no))
            let failure = try convert(source, to: .reference("kotlin/Result$Failure", nullable: false))
            instructions.append(.getField(JVMField(owner: "kotlin/Result$Failure", name: "exception", type: .reference("java/lang/Throwable", nullable: false), access: 0x11), failure, result)); jump(end)
            mark(no); instructions.append(.constant(.null, result)); mark(end)
            return JVMIntrinsicResult(value: result)
        }
    }
}
