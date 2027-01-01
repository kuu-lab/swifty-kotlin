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
        let semantic = program.sema.bindings.exprType(for: receiver)
        let decision = requireLeanResult(LeanJVMCoroutineMemberPlan.decision(
            memberName: memberName,
            argumentCount: args.count,
            hasSuspendFunctionType: signature?.isSuspend == true,
            suspendFunctionHasReceiver: signature?.receiver != nil,
            createCoroutineCalleeValid: createCoroutineCalleeValid,
            isContinuationReceiver: semantic.map { hasNominalAncestor($0) { $0 == "kotlin/coroutines/Continuation" } } ?? false,
            isResultReceiver: semantic.map { hasNominalAncestor($0) { $0 == "kotlin/Result" } } ?? false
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
        case .resultGetOrThrow, .resultIsSuccess, .resultIsFailure, .resultExceptionOrNull:
            guard let source else { throw fail("Lean selected an invalid JVM coroutine member lowering.", id) }
            let payload: JVMValue
            if source.type.referenceName == "kotlin/Result", !source.type.isNullable {
                let carrier = try resultPayloadType(source.type, at: id)
                payload = try jdkCall("kotlin/Result", "unbox-impl", [], carrier, receiver: source)!
            } else {
                payload = source
            }
            return JVMIntrinsicResult(value: try emitResultMember(
                decision.lowering, source: payload,
                resultType: { try program.expressionType(id) }, id: id
            ))
        }
    }

    private func emitResultMember(
        _ lowering: LeanJVMCoroutineMemberPlan.Lowering,
        source: JVMValue, preservesErasedResult: Bool = false,
        resultType: () throws -> JVMValueType, id: ExprID
    ) throws -> JVMValue? {
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        switch lowering {
        case .resultGetOrThrow:
            _ = try jdkCall("kotlin/ResultKt", "throwOnFailure", [object], .unit, arguments: [source])
            let result = try resultType()
            // A direct call consumes the logical payload's carrier. The
            // callable-reference helper instead keeps the erased result.
            if !preservesErasedResult, source.type.descriptor == object.descriptor,
               let semanticResult = program.sema.bindings.exprType(for: id),
               let box = JVMClasspathIndex.nominalBoxForErasedObject(
                   program.specialized(semanticResult), carrier: result, sema: program.sema, ctx: context
               ) {
                let nominal = try value(box)
                instructions.append(.copy(source, nominal))
                return try convert(nominal, to: result)
            }
            return result == .unit ? nil : try convert(source, to: result)
        case .resultIsSuccess, .resultIsFailure:
            let check = try value(.boolean)
            instructions.append(.instanceOf(source, "kotlin/Result$Failure", check))
            if lowering == .resultIsSuccess { instructions.append(.unary(.not, check, check)) }
            return check
        case .resultExceptionOrNull:
            let check = try value(.boolean), result = try value(.reference("java/lang/Throwable", nullable: true)), no = label(), end = label()
            instructions.append(.instanceOf(source, "kotlin/Result$Failure", check)); instructions.append(.jumpIfFalse(check, no))
            let failure = try convert(source, to: .reference("kotlin/Result$Failure", nullable: false))
            instructions.append(.getField(JVMField(owner: "kotlin/Result$Failure", name: "exception", type: .reference("java/lang/Throwable", nullable: false), access: 0x11), failure, result)); jump(end)
            mark(no); instructions.append(.constant(.null, result)); mark(end)
            return result
        default:
            throw fail("Lean selected an invalid JVM Result member lowering.", id)
        }
    }
}

extension JVMFunctionBuilder {
    /// The consumer Result declaration carries a raw Object payload. A
    /// reference captures or accepts a nominal Result, like Kotlin's JVM ABI.
    func resultMemberReference(_ id: ExprID, symbol: SymbolID, receiver: ExprID?, unbound: Bool) throws -> JVMValue? {
        guard !context.options.stdlibOnly, let receiver,
              let declared = program.sema.symbols.symbol(symbol),
              let file = declared.declSite?.start.file,
              context.sourceManager.origin(of: file) == .residualStdlib,
              let catalog = context.jvmTextLibraryBindings[file],
              let parent = program.sema.symbols.parentSymbol(for: symbol).flatMap(program.sema.symbols.symbol),
              parent.kind == .class,
              let semantic = program.sema.bindings.exprType(for: receiver),
              let signature = program.sema.symbols.functionSignature(for: symbol),
              !signature.isSuspend, signature.parameterTypes.isEmpty, signature.contextParameterTypes.isEmpty,
              let function = functionType(id), !function.isSuspend,
              function.receiver == nil, function.params.count == (unbound ? 1 : 0), function.contextReceivers.isEmpty,
              program.sema.bindings.callableReferenceBinding(for: id)?.isCallableReferenceAdapter != true,
              program.sema.bindings.callableReferenceBinding(for: id)?.boundContextParameterTypes.isEmpty != false,
              let imports = context.jvmImports else { return nil }
        if unbound {
            guard arena.callableRefReceiverTypeRef(for: id) != nil,
                  function.params.first == semantic,
                  case let .classType(receiverType) = program.sema.types.kind(of: semantic),
                  receiverType.classSymbol == parent.id, receiverType.nullability == .nonNull
            else { return nil }
        }
        let owner = parent.fqName.map(context.interner.resolve).joined(separator: "/")
        let name = context.interner.resolve(declared.name)
        let decision = requireLeanResult(LeanJVMCoroutineMemberPlan.decision(
            memberName: name, argumentCount: 0, hasSuspendFunctionType: false,
            suspendFunctionHasReceiver: false, createCoroutineCalleeValid: false,
            isContinuationReceiver: false,
            isResultReceiver: hasNominalAncestor(semantic) { $0 == "kotlin/Result" && $0 == owner }
        ))
        guard decision.lowering == .resultGetOrThrow || decision.lowering == .resultExceptionOrNull else { return nil }
        let boxedType: JVMValueType = .reference(owner, nullable: false)
        guard let carrier = imports.importedValueCarrier(for: boxedType),
              let info = imports.hierarchyClassInfo(owner) else { return nil }

        let expectedResult = decision.lowering == .resultGetOrThrow
            ? carrier.descriptor : "Ljava/lang/Throwable;"
        // Prefer the actual lowered member. Official getOrThrow is instead
        // a public Kotlin inline extension whose physical method is private.
        // Its metadata is valid for reflection identity, not invocation.
        let members = info.methods.filter {
            $0.isStatic && !$0.isProtected && !$0.isPackagePrivate && $0.kotlinFunction?.name == name
                && $0.kotlinFunction?.valueMemberParameterDescriptors?.isEmpty == true
                && $0.parameters.map(\.descriptor) == [carrier.descriptor]
                && $0.result.descriptor == expectedResult
        }
        let target: (owner: String, name: String, descriptor: String, flags: Int32)
        if members.count == 1, let member = members.first {
            target = (member.owner, member.name, member.descriptor, 0)
        } else {
            guard members.isEmpty, let facade = catalog.runtimeFacade,
                  let facadeInfo = imports.hierarchyClassInfo(facade),
                  let metadata = imports.kotlinMetadata(facadeInfo) else { return nil }
            let extensions = metadata.functions.filter { candidate in
                guard candidate.name == name, candidate.isPublic, candidate.flags & (1 << 10) != 0,
                      candidate.parameters.isEmpty,
                      case let .named(receiverName, _, false)? = candidate.receiver, receiverName == owner,
                      let descriptor = candidate.descriptor,
                      let parsed = try? JVMDescriptor.parse(descriptor)
                else { return false }
                return parsed.0.map(\.descriptor) == [carrier.descriptor] && parsed.1.descriptor == expectedResult
            }
            guard extensions.count == 1, let extensionMethod = extensions.first,
                  let descriptor = extensionMethod.descriptor else { return nil }
            target = (facade, extensionMethod.jvmName, descriptor, 1)
        }

        let boxed = unbound ? nil : try convert(convert(requireValue(receiver), to: carrier), to: boxedType)
        let resultType = try program.type(function.returnType)
        let number = program.nextClosure; program.nextClosure += 1
        let container = self.owner?.name ?? program.facadeName
        let helperRef = JVMFunctionReference(
            name: "$resultReference" + String(number), parameters: [boxedType],
            result: resultType, owner: container, ownerIsInterface: self.owner?.isInterface == true
        )
        let helper = JVMFunctionBuilder(program: program,
            declaration: FunDecl(range: arena.exprRange(id)!, name: context.interner.intern(helperRef.name), modifiers: [], body: .unit),
            reference: helperRef, owner: self.owner)
        helper.isStaticBody = true
        let boxedInput = try helper.value(boxedType)
        let source = try helper.convert(boxedInput, to: carrier)
        let returned = try helper.emitResultMember(
            decision.lowering, source: source, preservesErasedResult: true, resultType: { resultType }, id: id
        )
        helper.instructions.append(.returnValue(resultType == .unit ? nil : try returned.map { try helper.convert($0, to: resultType) }))
        program.syntheticFunctions[container, default: []].append(helper.finish())
        let className = container + "$Reference" + String(number)
        var generated = try program.closureClass(
            className, captures: unbound ? [] : [("bound", boxedType)],
            inputs: unbound ? [boxedType] : [], result: resultType,
            helper: helperRef, superclass: "kotlin/jvm/internal/FunctionReferenceImpl"
        )
        let arity = unbound ? 1 : 0
        try initializeReferenceSuperclass(&generated, arity: arity, bound: boxed,
            sourceOwner: target.owner, sourceName: name, signatureName: target.name,
            sourceDescriptor: target.descriptor, flags: target.flags)
        program.functionArities.insert(arity)
        program.closureClasses.append(generated)
        return try constructJDK(className, parameters: unbound ? [] : [boxedType],
                                arguments: boxed.map { [$0] } ?? [])
    }
}
