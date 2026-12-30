extension JVMFunctionBuilder {
    struct InlineReturn {
        let lambda: ExprID?
        let result: JVMValue?
        let end: Int
        let finalizerDepth: Int
    }
    struct InlineLambda {
        let id: ExprID
        let scopes: [[InternedString: Local]]
        let dispatch: JVMValue?
        let receiver: JVMValue?
        let contexts: [SymbolID: JVMValue]
        let returns: [InlineReturn]
        let arguments: [InternedString: InlineLambda]
        let lexicalLambda: ExprID?
        let stack: [SymbolID: Int]
    }
    func inlineArgument(_ name: InternedString) -> InlineLambda? {
        guard !scopes.contains(where: { $0[name] != nil }) else { return nil }
        return inlineArguments[name]
    }
    func inlineCall(_ args: [CallArgument], receiver: ExprID? = nil, receiverValue: JVMValue? = nil, id: ExprID, expectedResult: JVMValueType? = nil) throws -> JVMIntrinsicResult? {
        guard let binding = program.sema.bindings.callBinding(for: id) else { return nil }
        return try inlineBoundCall(args, binding: binding, receiver: receiver, receiverValue: receiverValue,
                                   id: id, expectedResult: expectedResult)
    }

    func inlineBoundCall(
        _ args: [CallArgument], binding: CallBinding, receiver: ExprID? = nil,
        receiverValue: JVMValue? = nil, id: ExprID, expectedResult: JVMValueType? = nil
    ) throws -> JVMIntrinsicResult? {
        guard let declaration = program.inlineDeclarations[binding.chosenCallee] else { return nil }
        // Nested user-level calls to the same inline function (e.g. synchronized
        // inside synchronized's lambda) are legal; only unbounded self-expansion
        // must fail, so bound re-entry depth instead of rejecting outright.
        guard (inlineStack[binding.chosenCallee] ?? 0) < 8 else { throw fail("Recursive JVM inline call.", id) }
        let savedScopes = scopes, savedThis = thisValue, savedReceiver = extensionValue, savedContexts = contextualReceivers
        let savedArguments = inlineArguments, savedReturns = inlineReturns, savedLambda = lambdaID
        let method = program.methods[binding.chosenCallee]
        let importedMember = program.textLibraryMethods[binding.chosenCallee]?.method.isStatic == false
        let dispatch: JVMValue?
        if method != nil || importedMember {
            dispatch = try (receiver != nil || receiverValue != nil) && declaration.receiverType == nil
                ? receiverValue ?? requireValue(receiver!)
                : instance(id)
        } else if declaration.receiverType == nil, receiver != nil || receiverValue != nil {
            dispatch = try receiverValue ?? receiver.map(requireValue)
        } else {
            dispatch = nil
        }
        let extensionReceiver = try declaration.receiverType == nil ? nil : receiverValue ?? receiver.map(requireValue) ?? implicitExtensionReceiver(id)
        var parameters: [InternedString: Local] = [:], lambdas: [InternedString: InlineLambda] = [:]
        let calleeSignature = program.sema.symbols.functionSignature(for: binding.chosenCallee)
        let varargIndex = declaration.valueParams.firstIndex(where: \.isVararg)
        let varargElement = try varargIndex.map { index in
            guard let signature = calleeSignature, signature.parameterTypes.indices.contains(index) else {
                throw fail("Missing JVM inline vararg component type.", id)
            }
            let erased = try program.varargComponentType(signature.parameterTypes[index])
            return try specializedVarargElement(at: index,
                erased: .reference("[" + erased.descriptor, nullable: false), binding: binding)
        }
        var varargValues: [(JVMValue, Bool)] = []
        func packedVararg(_ index: Int, values: [(JVMValue, Bool)]) throws -> Local {
            guard let element = varargElement else { throw fail("Missing JVM inline vararg component type.", id) }
            let array = try textVararg(values, element: element)
            return Local(value: array, mutable: false,
                symbol: calleeSignature.flatMap { $0.valueParameterSymbols.indices.contains(index) ? $0.valueParameterSymbols[index] : nil })
        }
        let parameterFacts = declaration.valueParams.enumerated().map { index, parameter in
            // Only a parameter declared with a function type takes an inlined
            // lambda. A lambda passed where the declaration says `T` (e.g.
            // plusElement(element: T)) is an ordinary value the body stores or
            // forwards, so it must be materialized as a closure local.
            var typeIsTypeParam = false
            if let calleeSignature, calleeSignature.parameterTypes.indices.contains(index),
               case .typeParam = program.sema.types.kind(of: calleeSignature.parameterTypes[index]) {
                typeIsTypeParam = true
            }
            var defaultIsLambdaLiteral = false
            if let defaultValue = parameter.defaultValue, case .lambdaLiteral = arena.expr(defaultValue) {
                defaultIsLambdaLiteral = true
            }
            return LeanParser.JVMInlineArgumentParameterFacts(
                isNoinline: parameter.isNoinline,
                isCrossinline: parameter.isCrossinline,
                typeIsTypeParam: typeIsTypeParam,
                hasDefault: parameter.defaultValue != nil,
                defaultIsLambdaLiteral: defaultIsLambdaLiteral,
                isVararg: parameter.isVararg
            )
        }
        let argumentFacts = args.enumerated().map { sourceIndex, argument in
            var expressionKind = LeanParser.JVMInlineArgumentExpressionKind.other
            var isShadowed = false, hasForwardBinding = false
            switch arena.expr(argument.expr) {
            case .lambdaLiteral:
                expressionKind = .lambdaLiteral
            case let .nameRef(name, _):
                expressionKind = .nameRef
                isShadowed = scopes.contains { $0[name] != nil }
                hasForwardBinding = inlineArguments[name] != nil
            default:
                break
            }
            return LeanParser.JVMInlineArgumentFacts(
                mappedParameter: binding.parameterMapping[sourceIndex],
                expressionKind: expressionKind,
                isShadowed: isShadowed,
                hasForwardBinding: hasForwardBinding
            )
        }
        let planOutcome = requireLeanResult(LeanParser.jvmInlineArgumentPlan(parameters: parameterFacts, arguments: argumentFacts))
        if case let .invalid(error) = planOutcome {
            throw fail(error == .missingDefaultExpression ? "Missing inline default expression." : "Invalid inline argument mapping.", id)
        }
        guard case let .valid(argumentPlan) = planOutcome else { throw fail("Invalid inline argument plan.", id) }
        for step in argumentPlan.explicit {
            let argument = args[step.sourceIndex]
            let i = step.parameterIndex
            let parameter = declaration.valueParams[i]
            guard !argument.isSpread || step.action == .varargValue else {
                throw fail("JVM inline spread requires a vararg parameter.", id)
            }
            switch step.action {
            case .varargValue:
                guard let element = varargElement else { throw fail("Missing JVM inline vararg component type.", id) }
                let source = try requireValue(argument.expr)
                let snapshot = try value(source.type)
                instructions.append(.copy(source, snapshot))
                varargValues.append(try varargInput(snapshot, argument: argument, element: element))
            case .inlineLiteral:
                guard case .lambdaLiteral = arena.expr(argument.expr) else { throw fail("Invalid inline argument plan.", id) }
                lambdas[parameter.name] = InlineLambda(id: argument.expr, scopes: scopes, dispatch: thisValue, receiver: extensionValue, contexts: contextualReceivers, returns: inlineReturns, arguments: inlineArguments, lexicalLambda: lambdaID, stack: inlineStack)
            case .forwardedInlineLambda:
                guard case let .nameRef(name, _) = arena.expr(argument.expr), let forwarded = inlineArgument(name) else { throw fail("Invalid inline argument plan.", id) }
                lambdas[parameter.name] = forwarded
            case .ordinaryValue:
                let source = try requireValue(argument.expr)
                var snapshot = try value(source.type)
                instructions.append(.copy(source, snapshot))
                var local = Local(value: snapshot, mutable: false)
                if let signature = program.sema.symbols.functionSignature(for: binding.chosenCallee) {
                    local.symbol = signature.valueParameterSymbols.indices.contains(i) ? signature.valueParameterSymbols[i] : nil
                    if signature.parameterTypes.indices.contains(i) {
                        if case let .functionType(f) = program.sema.types.kind(of: signature.parameterTypes[i]) { local.functionType = f }
                        // Box a primitive argument once when the parameter is
                        // declared as a reference type. Otherwise every read of
                        // the inlined parameter re-boxes, so e.g. synchronized's
                        // lock would monitor-enter/-exit different objects.
                        // Resolve declared types against THIS call's type
                        // arguments: program.inlineTypeArguments still holds the
                        // enclosing inline frame's mapping here.
                        var innerMapping: [SymbolID: TypeID] = [:]
                        let symbols = signature.typeParameterSymbols
                        let arguments = binding.substitutedTypeArguments
                        let selected = symbols.count == arguments.count ? symbols : Array(symbols.suffix(arguments.count))
                        for (symbol, type) in zip(selected, arguments) { innerMapping[symbol] = program.specialized(type) }
                        let declared = try program.type(program.specialized(signature.parameterTypes[i], mapping: innerMapping))
                        if case .reference = declared, snapshot.type.referenceName == nil {
                            snapshot = try convert(snapshot, to: declared)
                            local = Local(value: snapshot, mutable: false, functionType: local.functionType, symbol: local.symbol)
                        }
                    }
                }
                parameters[parameter.name] = local
            }
        }
        if let index = varargIndex, !varargValues.isEmpty {
            parameters[declaration.valueParams[index].name] = try packedVararg(index, values: varargValues)
        }
        let savedTypes = program.inlineTypeArguments
        if let signature = program.sema.symbols.functionSignature(for: binding.chosenCallee) {
            let symbols = signature.typeParameterSymbols
            let arguments = binding.substitutedTypeArguments
            let selected = symbols.count == arguments.count ? symbols : Array(symbols.suffix(arguments.count))
            let actual = arguments.map { program.specialized($0) }
            for (symbol, type) in zip(selected, actual) {
                if program.sema.symbols.symbol(symbol)?.flags.contains(.reifiedTypeParameter) == true, !program.validReifiedArgument(type) {
                    throw fail("A non-reified type parameter cannot be used as a reified argument.", id)
                }
                program.inlineTypeArguments[symbol] = type
            }
        }
        scopes = [parameters, [:]]; inlineArguments = lambdas; lambdaID = nil
        thisValue = dispatch; extensionValue = extensionReceiver
        contextualReceivers = [:]
        if let dispatch, let owner = program.sema.symbols.parentSymbol(for: binding.chosenCallee) {
            contextualReceivers[owner] = dispatch
            contextualReceivers[SyntheticSymbolScheme.receiverParameterSymbol(for: owner)] = dispatch
        }
        if let receiver = extensionReceiver ?? dispatch {
            contextualReceivers[SyntheticSymbolScheme.receiverParameterSymbol(for: binding.chosenCallee)] = receiver
            if let property = program.sema.symbols.propertySymbol(forAccessor: binding.chosenCallee)
                ?? program.sema.symbols.accessorOwnerProperty(for: binding.chosenCallee) {
                contextualReceivers[SyntheticSymbolScheme.receiverParameterSymbol(for: property)] = receiver
            }
        }
        inlineStack[binding.chosenCallee, default: 0] += 1
        defer {
            program.inlineTypeArguments = savedTypes
            scopes = savedScopes; thisValue = savedThis; extensionValue = savedReceiver; contextualReceivers = savedContexts
            inlineArguments = savedArguments; inlineReturns = savedReturns; lambdaID = savedLambda
            if let depth = inlineStack[binding.chosenCallee], depth > 1 {
                inlineStack[binding.chosenCallee] = depth - 1
            } else {
                inlineStack.removeValue(forKey: binding.chosenCallee)
            }
        }
        for step in argumentPlan.defaults {
            let i = step.parameterIndex
            let parameter = declaration.valueParams[i]
            switch step.action {
            case .emptyVararg:
                scopes[0][parameter.name] = try packedVararg(i, values: [])
            case .inlineLiteral:
                guard let expression = parameter.defaultValue else { throw fail("Missing inline default expression.", id) }
                guard case .lambdaLiteral = arena.expr(expression) else { throw fail("Invalid inline argument plan.", id) }
                inlineArguments[parameter.name] = InlineLambda(id: expression, scopes: scopes, dispatch: thisValue, receiver: extensionValue, contexts: contextualReceivers, returns: inlineReturns, arguments: inlineArguments, lexicalLambda: lambdaID, stack: inlineStack)
            case .ordinaryValue:
                guard let expression = parameter.defaultValue else { throw fail("Missing inline default expression.", id) }
                let returned = try self.expression(expression)
                if terminated { return JVMIntrinsicResult(value: nil) }
                guard let source = returned else { throw fail("Inline default requires a value.", id) }
                var local = Local(value: source, mutable: false)
                if let signature = program.sema.symbols.functionSignature(for: binding.chosenCallee), signature.parameterTypes.indices.contains(i), case let .functionType(f) = program.sema.types.kind(of: signature.parameterTypes[i]) { local.functionType = f }
                scopes[0][parameter.name] = local
            }
        }
        let type = try expectedResult ?? program.expressionType(id)
        let physicalResult = program.references[binding.chosenCallee]?.result ?? method?.result
        let result = type == .unit || physicalResult == .unit ? nil : try value(type), end = label()
        inlineReturns = [InlineReturn(lambda: nil, result: result, end: end, finalizerDepth: finalizers.count)]
        switch declaration.body {
        case let .expr(body, _):
            let returned = try expression(body, discarded: result == nil)
            if !terminated, let result, let returned { instructions.append(.copy(try convert(returned, to: result.type), result)) }
        case let .block(body, _): for statement in body where !terminated { _ = try expression(statement, discarded: true) }
        case .unit: throw fail("Inline function requires a body.", id)
        }
        mark(end)
        return JVMIntrinsicResult(value: result)
    }
    func expandLambda(_ lambda: InlineLambda, args: [CallArgument], id: ExprID, receiver: JVMValue? = nil) throws -> JVMValue? {
        guard let signature = functionType(lambda.id) else { throw fail("Unsupported inline lambda.", id) }
        var values: [JVMValue] = []
        if signature.receiver != nil, args.count == signature.params.count {
            guard let receiver = receiver ?? extensionValue ?? thisValue else { throw fail("Inline receiver lambda requires this.", id) }
            values.append(receiver)
        }
        for argument in args { values.append(try requireValue(argument.expr)) }
        return try expandLambda(lambda, values: values, id: id)
    }
    func expandLambda(_ lambda: InlineLambda, values inputs: [JVMValue], id: ExprID) throws -> JVMValue? {
        guard case let .lambdaLiteral(names, body, _, _) = arena.expr(lambda.id), let signature = functionType(lambda.id) else { throw fail("Unsupported inline lambda.", id) }
        var values = inputs
        guard values.count == signature.params.count + (signature.receiver == nil ? 0 : 1) else { throw fail("Inline lambda arity mismatch.", id) }
        let savedScopes = scopes, savedThis = thisValue, savedReceiver = extensionValue, savedContexts = contextualReceivers
        let savedArguments = inlineArguments, savedReturns = inlineReturns, savedLambda = lambdaID
        scopes = lambda.scopes + [[:]]; thisValue = lambda.dispatch; extensionValue = lambda.receiver; contextualReceivers = lambda.contexts
        inlineArguments = lambda.arguments; inlineReturns = lambda.returns; lambdaID = lambda.lexicalLambda
        let savedStack = inlineStack
        inlineStack = lambda.stack
        defer {
            inlineStack = savedStack
            scopes = savedScopes; thisValue = savedThis; extensionValue = savedReceiver; contextualReceivers = savedContexts
            inlineArguments = savedArguments; inlineReturns = savedReturns; lambdaID = savedLambda
        }
        if signature.receiver != nil {
            extensionValue = values.removeFirst()
            contextualReceivers[SyntheticSymbolScheme.lambdaReceiverSymbol(for: lambda.id)] = extensionValue
        }
        let parameters = names.isEmpty && signature.params.count == 1 ? [context.interner.intern("it")] : names
        for (i, pair) in zip(parameters, values).enumerated() {
            let symbol = SymbolID(rawValue: Int32(clamping: -1_000_000 - Int64(lambda.id.rawValue) * 256 - Int64(i + (signature.receiver == nil ? 0 : 1))))
            var local = Local(value: pair.1, mutable: false, symbol: symbol)
            if case let .functionType(f) = program.sema.types.kind(of: signature.params[i]) { local.functionType = f }
            scopes[scopes.count - 1][pair.0] = local
        }
        let type = try program.type(signature.returnType), result = type == .unit ? nil : try value(type), end = label()
        inlineReturns.append(InlineReturn(lambda: lambda.id, result: result, end: end, finalizerDepth: finalizers.count))
        let returned = try expression(body, discarded: result == nil)
        if !terminated, let result, let returned { instructions.append(.copy(try convert(returned, to: result.type), result)) }
        mark(end)
        return result
    }
    func inlineReturn(_ id: ExprID, returned: ExprID?) throws -> Bool {
        let target = program.sema.bindings.lambdaReturnTargets[id]
        let frame = target.flatMap { target in inlineReturns.last { $0.lambda == target } } ?? (target == nil ? inlineReturns.last { $0.lambda == nil } : nil)
        guard let frame else { return false }
        let value = try returned.flatMap { try expression($0, discarded: frame.result == nil) }
        if terminated { return true }
        if let result = frame.result {
            guard let value else { throw fail("Inline return requires a value.", id) }
            instructions.append(.copy(try convert(value, to: result.type), result))
        }
        try emitFinalizers(leavingInline: frame.finalizerDepth)
        if !terminated { jump(frame.end) }
        return true
    }
}
