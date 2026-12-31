import Foundation

extension JVMProgramBuilder {
    func noteFunctionTypes(_ id: TypeID) {
        switch sema.types.kind(of: id) {
        case let .functionType(f):
            let inputs = f.contextReceivers + [f.receiver].compactMap { $0 } + f.params
            functionArities.insert(inputs.count + (f.isSuspend ? 1 : 0))
            for t in inputs + [f.returnType] { noteFunctionTypes(t) }
        case let .classType(t):
            for arg in t.args { switch arg { case let .invariant(t), let .out(t), let .in(t): noteFunctionTypes(t); case .star: break } }
        default: break
        }
    }
    /// FunctionN erases a value to Object, not its value-class carrier.
    /// Recover the nominal box only when the semantic type and its imported
    /// box/unbox pair prove that this physical carrier is the underlying value.
    fileprivate func erasedFunctionBoundaryBox(_ semantic: TypeID, carrier: JVMValueType) -> JVMValueType? {
        JVMClasspathIndex.nominalBoxForErasedObject(
            specialized(semantic), carrier: carrier, sema: sema, ctx: context)
    }

    func addingSyntheticMethods(_ type: JVMClass) -> JVMClass {
        var result = type; result.functions += syntheticFunctions[type.name] ?? []; return result
    }
}

extension JVMFunctionBuilder {
    func readLocal(_ local: Local) throws -> JVMValue {
        if let symbol = local.delegateSymbol {
            let (delegate, token) = try localDelegate(local)
            return try readDelegate(delegate, symbol: symbol, token: token, type: local.value.type)
        }
        let resultType: JVMValueType = local.lateName == nil ? local.value.type : .reference(local.value.type.referenceName!, nullable: true)
        let result = try value(resultType)
        if let cell = local.cell {
            let index = try constant(.int(0), .int); instructions.append(.arrayGet(cell, index, result))
        } else { instructions.append(.copy(local.value, result)) }
        if let name = local.lateName { _ = try checkLateinit(result, name: name); return try convert(result, to: local.value.type) }
        return result
    }
    func writeLocal(_ local: Local, _ source: JVMValue) throws {
        if let symbol = local.delegateSymbol {
            let (delegate, token) = try localDelegate(local)
            try writeDelegate(delegate, symbol: symbol, token: token, source: source); return
        }
        if let cell = local.cell {
            let index = try constant(.int(0), .int); instructions.append(.arraySet(cell, index, source))
        } else { instructions.append(.copy(source, local.value)) }
    }
    func functionType(_ id: ExprID) -> FunctionType? {
        guard let type = program.sema.bindings.functionValueExpectedType(for: id)
            ?? program.sema.bindings.samUnderlyingFunctionType(for: id)
            ?? program.sema.bindings.exprType(for: id),
              case let .functionType(f) = program.sema.types.kind(of: type) else { return nil }
        return f
    }
    func invoke(_ function: JVMValue, signature: FunctionType, arguments: [JVMValue], resultType: JVMValueType? = nil, at id: ExprID? = nil) throws -> JVMValue? {
        let parameters = signature.contextReceivers + [signature.receiver].compactMap { $0 } + signature.params
        var arguments = arguments
        if let id, !signature.contextReceivers.isEmpty, arguments.count + signature.contextReceivers.count == parameters.count {
            let symbols = program.sema.bindings.callableValueCallBinding(for: id)?.contextReceiverSymbols ?? []
            let values = try signature.contextReceivers.enumerated().map { index, type in
                try contextArgument(type, symbol: symbols.indices.contains(index) ? symbols[index] : nil, at: id)
            }
            arguments = values + arguments
        }
        guard arguments.count == parameters.count, parameters.count <= 22 else { throw fail("JVM function-value argument count mismatch.") }
        program.functionArities.insert(parameters.count + (signature.isSuspend ? 1 : 0))
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let composable = id.flatMap { program.sema.bindings.callableValueCallBinding(for: $0) }.map { callable in
            if case let .localValue(symbol) = callable.target {
                return program.sema.composableFunctionParameters.contains(symbol)
            }
            return false
        } ?? false
        var args: [JVMValue] = []
        for (arg, semantic) in zip(arguments, parameters) {
            if !signature.isSuspend, !composable,
               let boxed = program.erasedFunctionBoundaryBox(semantic, carrier: arg.type) {
                let nominal = try convert(arg, to: boxed)
                // Erase the reference, not the carrier. Ordinary convert
                // deliberately unboxes a value class going to its carrier.
                let erased = try value(object)
                instructions.append(.copy(nominal, erased))
                args.append(erased)
            } else {
                args.append(try convert(arg, to: object))
            }
        }
        let result = try resultType ?? program.type(signature.returnType)
        if composable {
            guard let composer = activeComposer else { throw fail("JVM Compose callback requires an active Composer.", id) }
            let changed = try constant(.int(0), .int)
            args.append(try convert(composer, to: object))
            args.append(try convert(changed, to: object))
            program.functionArities.insert(args.count)
            let returned = try jdkCall("kotlin/jvm/functions/Function" + String(args.count), "invoke",
                                       Array(repeating: object, count: args.count), object,
                                       receiver: function, arguments: args, interface: true,
                                       resolved: result == .unit ? object : result)
            return result == .unit ? nil : returned
        }
        if signature.isSuspend {
            var method = JVMForeignMethod(owner: "kotlin/jvm/functions/Function" + String(parameters.count + 1), name: "invoke", descriptor: "(" + Array(repeating: object.descriptor, count: parameters.count).joined() + ")" + object.descriptor, parameters: Array(repeating: object, count: parameters.count), result: object, isStatic: false, isInterface: true, isAbstract: true)
            method.isSuspend = true
            let returned = result == .unit ? nil : try value(result)
            instructions.append(.foreignCall(method, receiver: function, arguments: args, result: returned))
            return returned
        }
        let boxedResult = program.erasedFunctionBoundaryBox(signature.returnType, carrier: result)
        let owner = "kotlin/jvm/functions/Function" + String(parameters.count)
        let receiver = function.type.referenceName == "kotlin/reflect/KFunction"
            ? try convert(function, to: .reference(owner, nullable: false)) : function
        let returned = try jdkCall(owner, "invoke", Array(repeating: object, count: parameters.count), object, receiver: receiver, arguments: args, interface: true, resolved: result == .unit || boxedResult != nil ? object : result)
        if let boxedResult, let returned {
            // FunctionN already returned a nominal box. A regular conversion
            // from the Object carrier would box it again; cast, then unbox.
            let boxed = try value(boxedResult)
            instructions.append(.copy(returned, boxed))
            return try convert(boxed, to: result)
        }
        return result == .unit ? nil : returned
    }
    private func selectedInheritedInvokeType(_ receiver: ExprID, argumentCount: Int, id: ExprID) -> FunctionType? {
        let sema = program.sema
        guard let semantic = sema.bindings.exprType(for: receiver),
              case let .classType(nominal) = sema.types.kind(of: program.specialized(semantic)),
              let binding = sema.bindings.callBinding(for: id),
              let chosen = sema.symbols.symbol(binding.chosenCallee),
              context.interner.resolve(chosen.name) == "invoke",
              let owner = sema.symbols.parentSymbol(for: binding.chosenCallee),
              let signature = sema.symbols.functionSignature(for: binding.chosenCallee),
              signature.parameterTypes.count == argumentCount, signature.contextParameterTypes.isEmpty,
              !signature.isSuspend,
              let inherited = sema.types.inheritedFunctionNClassType(of: nominal, arity: argumentCount)
        else { return nil }
        // An exact inherited FunctionN member can use the erased invoke ABI.
        // A zero-argument override has the same slot; do not capture a distinct
        // overload offered by an implementing class.
        guard owner == inherited.classSymbol || (argumentCount == 0
              && sema.types.isNominalSubtypeSymbol(owner, of: inherited.classSymbol)) else { return nil }
        return sema.types.nominalFunctionType(for: sema.types.make(.classType(inherited)))
    }

    private func invokeValue(_ function: JVMValue, signature: FunctionType, leading: [JVMValue] = [],
                             args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult {
        var values = leading
        for arg in args { values.append(try requireValue(arg.expr)) }
        return JVMIntrinsicResult(value: try invoke(function, signature: signature, arguments: values, resultType: program.expressionType(id), at: id))
    }

    func functionValueCall(_ callee: ExprID, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        if case let .nameRef(name, _) = arena.expr(callee), let lambda = inlineArgument(name) { return JVMIntrinsicResult(value: try expandLambda(lambda, args: args, id: id)) }
        if let binding = program.sema.bindings.callBinding(for: id), program.references[binding.chosenCallee] != nil || program.methods[binding.chosenCallee] != nil || context.jvmImports?.method(for: binding.chosenCallee) != nil { return nil }
        var signature = functionType(callee)
        if let bound = program.sema.bindings.callableValueCallBinding(for: id), case let .functionType(f) = program.sema.types.kind(of: bound.functionType) { signature = f }
        if signature == nil, case let .nameRef(name, _) = arena.expr(callee) { signature = try? lookup(name).functionType }
        guard let signature = signature ?? selectedInheritedInvokeType(callee, argumentCount: args.count, id: id) else { return nil }
        guard args.allSatisfy({ $0.label == nil && !$0.isSpread }) else { throw fail("Unsupported JVM function arguments.", id) }
        let function = try requireValue(callee)
        var values: [JVMValue] = []
        if signature.receiver != nil, args.count == signature.params.count {
            guard let receiver = implicitExtensionReceiver(id) else { throw fail("Function with receiver requires an argument.", id) }
            values.append(receiver)
        }
        return try invokeValue(function, signature: signature, leading: values, args: args, id: id)
    }
    func extensionOrInvoke(_ receiver: ExprID, name: InternedString, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard args.allSatisfy({ !$0.isSpread }) else { return nil }
        if let result = try inlineCall(args, receiver: receiver, id: id) { return result }
        if context.interner.resolve(name) == "invoke", case let .nameRef(n, _) = arena.expr(receiver), let lambda = inlineArgument(n) { return JVMIntrinsicResult(value: try expandLambda(lambda, args: args, id: id)) }
        // An explicit invoke receiver is already the function value. Reading
        // its property again would use that function as the getter's owner.
        if context.interner.resolve(name) == "invoke",
           let signature = functionType(receiver) ?? selectedInheritedInvokeType(receiver, argumentCount: args.count, id: id) {
            let function = try requireValue(receiver)
            return try invokeValue(function, signature: signature, args: args, id: id)
        }
        if let lambda = inlineArgument(name), functionType(lambda.id)?.receiver != nil {
            return JVMIntrinsicResult(value: try expandLambda(lambda, args: args, id: id, receiver: requireValue(receiver)))
        }
        if let bound = program.sema.bindings.callableValueCallBinding(for: id),
           let callee = bound.extensionCallableExpr,
           case let .functionType(signature) = program.sema.types.kind(of: bound.functionType) {
            let object = try requireValue(receiver), function = try requireValue(callee)
            return try invokeValue(function, signature: signature, leading: [object], args: args, id: id)
        }
        if let bound = program.sema.bindings.callableValueCallBinding(for: id),
           case let .localValue(symbol) = bound.target,
           let property = program.properties[symbol],
           case let .functionType(signature) = program.sema.types.kind(of: bound.functionType) {
            let object = try requireValue(receiver)
            let function = try readProperty(property, receiver: object, at: id, special: isSuper(receiver), superReceiver: receiver)
            let values: [JVMValue] = signature.receiver != nil && args.count == signature.params.count ? [object] : []
            return try invokeValue(function, signature: signature, leading: values, args: args, id: id)
        }
        if let bound = program.sema.bindings.invokeOperatorPropertyCalls[id], let property = program.properties[bound.property], case let .functionType(signature) = program.sema.types.kind(of: bound.propertyType) {
            let function = try readProperty(property, receiver: requireValue(receiver), at: id, special: false)
            return try invokeValue(function, signature: signature, args: args, id: id)
        }
        if let bound = program.sema.bindings.callableValueCallBinding(for: id),
           case let .localValue(symbol) = bound.target,
           let local = try? lookup(name), local.symbol == symbol,
           case let .functionType(signature) = program.sema.types.kind(of: bound.functionType), signature.receiver != nil {
            let object = try requireValue(receiver), function = try readLocal(local)
            return try invokeValue(function, signature: signature, leading: [object], args: args, id: id)
        }
        guard let binding = program.sema.bindings.callBinding(for: id), let signature = program.sema.symbols.functionSignature(for: binding.chosenCallee), signature.receiverType != nil, program.extensionSymbols.contains(binding.chosenCallee) else { return nil }
        if let reference = program.references[binding.chosenCallee] {
            var values = [try convert(requireValue(receiver), to: reference.parameters[0])]
            for (arg, type) in zip(args, reference.parameters.dropFirst()) { values.append(try convert(requireValue(arg.expr), to: type)) }
            guard values.count == reference.parameters.count else { throw fail("JVM extension argument mismatch.", id) }
            let result = reference.result == .unit ? nil : try value(reference.result)
            instructions.append(.call(reference, values, result))
            return JVMIntrinsicResult(value: try result.map { try convert($0, to: program.expressionType(id)) })
        }
        if let method = program.methods[binding.chosenCallee] {
            let dispatch = try instance(id), extensionReceiver = try convert(requireValue(receiver), to: method.parameters[0])
            var values = [extensionReceiver]
            for (arg, type) in zip(args, method.parameters.dropFirst()) { values.append(try convert(requireValue(arg.expr), to: type)) }
            guard values.count == method.parameters.count else { throw fail("JVM member extension argument mismatch.", id) }
            let result = method.result == .unit ? nil : try value(program.expressionType(id))
            instructions.append(.foreignCall(method, receiver: dispatch, arguments: values, result: result))
            return JVMIntrinsicResult(value: result)
        }
        return nil
    }
    func closure(_ id: ExprID, destination: JVMValue? = nil, composable: Bool = false, capturedComposer: JVMValue? = nil) throws -> JVMValue {
        guard case let .lambdaLiteral(parameters, body, _, _) = arena.expr(id), let function = functionType(id) else { throw fail("Unsupported JVM lambda type or SAM conversion.", id) }
        program.noteFunctionTypes(program.sema.bindings.exprType(for: id)!)
        let number = program.nextClosure; program.nextClosure += 1
        let container = owner?.name ?? program.facadeName
        let visible = localCaptureEnvironment()
        let symbols = Set(visible.values.compactMap(\.symbol))
        var free = Set(CaptureAnalyzer().collectCapturedOuterSymbols(in: body, ast: program.ast, sema: program.sema, outerSymbols: symbols, skipNestedClosures: false))
        free.formUnion(localReferenceCaptureSymbols(in: body))
        if let range = arena.exprRange(body) {
            for (call, binding) in program.sema.bindings.callableValueCalls {
                guard case let .localValue(symbol) = binding.target, symbols.contains(symbol),
                      let callRange = arena.exprRange(call), callRange.start.file == range.start.file,
                      callRange.start.offset >= range.start.offset, callRange.end.offset <= range.end.offset else { continue }
                free.insert(symbol)
            }
        }
        let captured = visible.filter { $0.value.symbol.map { free.contains($0) } ?? true }.sorted {
            context.interner.resolve($0.key).utf8.lexicographicallyPrecedes(context.interner.resolve($1.key).utf8)
        }
        var captures: [(String, JVMValue)] = captured.enumerated().map { ("capture\($0.offset)", $0.element.value.cell ?? $0.element.value.value) }
        let dispatchIndex: Int? = !beforeDelegation && thisValue != nil ? captures.count : nil
        if let thisValue, !beforeDelegation { captures.append(("dispatch", thisValue)) }
        let extensionIndex: Int? = extensionValue != nil ? captures.count : nil
        if let extensionValue { captures.append(("extension", extensionValue)) }
        let composerIndex = capturedComposer.map { _ in captures.count }
        if let capturedComposer { captures.append(("composer", capturedComposer)) }
        let contexts = contextualReceivers.filter { !beforeDelegation || $0.value.slot != thisValue?.slot }.sorted { $0.key.rawValue < $1.key.rawValue }
        let contextIndex = captures.count
        for (i, receiver) in contexts.enumerated() { captures.append(("receiver\(i)", receiver.value)) }
        let argumentIndex = captures.count
        for (i, argument) in contextArguments.enumerated() { captures.append(("context\(i)", argument.value)) }
        let tokenIndex = captures.count
        let tokenTypes = reifiedCaptureTypes(body)
        for (i, type) in tokenTypes.enumerated() {
            let token = try materializeReifiedToken(type)
            captures.append(("type\(i)Class", token.klass))
            captures.append(("type\(i)Nullable", token.nullable))
            captures.append(("type\(i)MutableKind", token.mutableKind))
        }
        let semanticInputs = function.contextReceivers + [function.receiver].compactMap { $0 } + function.params
        let logicalInputs = try semanticInputs.map(program.type)
        let inputTypes = logicalInputs + (composable ? JVMCompose.suffix : [])
        let resultType = try program.type(function.returnType)
        let unitType = JVMValueType.reference("kotlin/Unit", nullable: false)
        let helperResultType = resultType == .unit ? unitType : resultType
        let helperRef = JVMFunctionReference(name: "$lambda" + String(number), parameters: captures.map { $0.1.type } + inputTypes, result: helperResultType, owner: container, ownerIsInterface: owner?.isInterface == true)
        guard helperRef.parameters.reduce(0, { $0 + $1.width }) <= 255, captures.map({ $0.1.type }).reduce(1, { $0 + $1.width }) <= 255 else { throw fail("JVM lambda capture/parameter slot limit exceeded.", id) }
        let declaration = FunDecl(range: arena.exprRange(id)!, name: context.interner.intern(helperRef.name), modifiers: [], valueParams: [], body: .expr(body, arena.exprRange(body)!))
        let helper = JVMFunctionBuilder(program: program, declaration: declaration, reference: helperRef, owner: owner)
        helper.isStaticBody = true; helper.lambdaID = id; helper.isSuspendBody = function.isSuspend
        helper.backingProperty = backingProperty
        let values = try helperRef.parameters.map { try helper.value($0) }
        if composable { helper.activeComposer = values[captures.count + logicalInputs.count] }
        if let composerIndex { helper.activeComposer = values[composerIndex] }
        for (i, entry) in captured.enumerated() {
            var local = entry.value
            if local.cell != nil { local.cell = values[i]; local = Local(value: try helper.value(entry.value.value.type), mutable: entry.value.mutable, cell: values[i], functionType: entry.value.functionType, symbol: entry.value.symbol) }
            else { local = Local(value: values[i], mutable: false, functionType: entry.value.functionType, symbol: entry.value.symbol) }
            local.delegateSymbol = entry.value.delegateSymbol; local.lateName = entry.value.lateName
            helper.scopes[0][entry.key] = local
        }
        if let dispatchIndex { helper.thisValue = values[dispatchIndex] }
        if let extensionIndex { helper.extensionValue = values[extensionIndex] }
        for (i, entry) in contexts.enumerated() { helper.contextualReceivers[entry.key] = values[contextIndex + i] }
        helper.contextArguments = contextArguments.enumerated().map { ($0.element.type, values[argumentIndex + $0.offset]) }
        for (i, type) in tokenTypes.enumerated() {
            if case let .typeParam(t) = program.sema.types.kind(of: type) {
                let offset = tokenIndex + i * ReifiedRuntimeToken.captureWidth
                helper.reifiedRuntimeTokens[t.symbol] = ReifiedRuntimeToken(klass: values[offset], nullable: values[offset + 1], mutableKind: values[offset + 2])
            }
        }
        var inputIndex = captures.count
        for type in function.contextReceivers {
            helper.contextArguments.append((type, values[inputIndex]))
            inputIndex += 1
        }
        if function.receiver != nil {
            helper.extensionValue = values[inputIndex]
            helper.contextualReceivers[SyntheticSymbolScheme.lambdaReceiverSymbol(for: id)] = values[inputIndex]
            inputIndex += 1
        }
        let names = parameters.isEmpty && function.params.count == 1 ? [context.interner.intern("it")] : parameters
        guard names.count == function.params.count else { throw fail("JVM lambda parameter count mismatch.", id) }
        helper.scopes.append([:])
        for (i, param) in names.enumerated() {
            var local = Local(value: values[inputIndex + i], mutable: false)
            if case let .functionType(type) = program.sema.types.kind(of: function.params[i]) { local.functionType = type }
            local.symbol = SymbolID(rawValue: Int32(clamping: -1_000_000 - Int64(id.rawValue) * 256 - Int64(i + (function.receiver == nil ? 0 : 1))))
            helper.scopes[helper.scopes.count - 1][param] = local
        }
        let returned = try helper.expression(body, discarded: resultType == .unit)
        if !helper.terminated {
            if resultType == .unit {
                let unit = try helper.value(unitType)
                helper.instructions.append(.getStatic(JVMField(owner: "kotlin/Unit", name: "INSTANCE", type: unitType, access: 0x19), unit))
                helper.instructions.append(.returnValue(unit))
            }
            else {
                guard let returned else { throw fail("JVM lambda must return a value.", id) }
                helper.instructions.append(.returnValue(try helper.convert(returned, to: resultType)))
            }
        }
        program.syntheticFunctions[container, default: []].append(helper.finish())
        let continuationType = JVMValueType.reference("kotlin/coroutines/Continuation", nullable: false)
        let objectType = JVMValueType.reference("java/lang/Object", nullable: true)
        let invokedInputs = inputTypes + (function.isSuspend ? [continuationType] : [])
        var instantiatedInputs = invokedInputs.map { $0 == .unit ? unitType : $0.boxedCarrier }
        var instantiatedResult = function.isSuspend ? objectType : (resultType == .unit ? unitType : resultType.boxedCarrier)
        if !function.isSuspend, !composable {
            for (index, semantic) in semanticInputs.enumerated() {
                if let boxed = program.erasedFunctionBoundaryBox(semantic, carrier: logicalInputs[index]) {
                    instantiatedInputs[index] = boxed
                }
            }
            if let boxed = program.erasedFunctionBoundaryBox(function.returnType, carrier: resultType) {
                instantiatedResult = boxed
            }
        }
        let arity = invokedInputs.count
        if composable { program.functionArities.insert(arity) }
        let adapterReference = JVMFunctionReference(
            name: "$lambdaInvoke" + String(number),
            parameters: captures.map { $0.1.type } + instantiatedInputs,
            result: instantiatedResult,
            owner: container,
            ownerIsInterface: owner?.isInterface == true
        )
        let adapterDeclaration = FunDecl(range: arena.exprRange(id)!, name: context.interner.intern(adapterReference.name), modifiers: [], body: .unit)
        let adapter = JVMFunctionBuilder(program: program, declaration: adapterDeclaration, reference: adapterReference, owner: owner)
        adapter.isStaticBody = true
        let adapterValues = try adapterReference.parameters.map { try adapter.value($0) }
        let captureValues = Array(adapterValues.prefix(captures.count))
        let dynamicInputs = Array(adapterValues.dropFirst(captures.count))
        var implementationArguments = captureValues
        for (source, targetType) in zip(dynamicInputs, invokedInputs) {
            implementationArguments.append(try adapter.convert(source, to: targetType))
        }
        let implementation = function.isSuspend ? helperRef.suspendABI : helperRef
        let implementationResult = implementation.result == .unit ? nil : try adapter.value(implementation.result)
        adapter.instructions.append(.call(implementation, implementationArguments, implementationResult))
        if let implementationResult {
            adapter.instructions.append(.returnValue(try adapter.convert(implementationResult, to: instantiatedResult)))
        } else {
            adapter.instructions.append(.returnValue(nil))
        }
        program.syntheticFunctions[container, default: []].append(adapter.finish())

        let functionInterface = JVMValueType.reference("kotlin/jvm/functions/Function" + String(arity), nullable: false)
        let result = try destination ?? value(functionInterface)
        // Exported inline defaults must expose the physical lambda object to
        // Kotlin's bytecode inliner. A captureless default is assigned directly
        // from its singleton field, not an invokedynamic call site.
        if let destination, captures.isEmpty,
           !function.isSuspend, !composable, destination.type.referenceName == functionInterface.referenceName {
            let name = container + "$defaultLambda$" + String(number)
            let instanceType = JVMValueType.reference(name, nullable: false)
            var generated = try program.closureClass(
                name, captures: [], inputs: instantiatedInputs, result: instantiatedResult, helper: adapterReference
            )
            let field = JVMField(owner: name, name: "INSTANCE", type: instanceType, access: 0x19)
            let instance = JVMValue(slot: 0, type: instanceType)
            let constructor = JVMForeignMethod.constructor(of: name)
            generated.extraFields.append(field)
            generated.functions.append(program.rawFunction(
                name, name: "<clinit>", parameters: [], result: .unit, access: 8,
                locals: [instance], instructions: [
                    .allocate(name, instance), .foreignCall(constructor, receiver: instance, arguments: [], result: nil),
                    .putStatic(field, instance), .returnValue(nil)
                ]
            ))
            program.closureClasses.append(generated)
            instructions.append(.getStatic(field, destination))
            return destination
        }
        if let destination, !captures.isEmpty,
           !function.isSuspend, !composable, destination.type.referenceName == functionInterface.referenceName,
           tokenTypes.isEmpty, function.contextReceivers.isEmpty, contextArguments.isEmpty {
            let name = container + "$defaultLambda$" + String(number)
            // Kotlin's default-lambda inliner identifies constructor capture
            // fields by their physical names and direct assignments.
            let generated = try program.closureClass(
                name, captures: captures.map { ("$" + $0.0, $0.1.type) },
                inputs: instantiatedInputs, result: instantiatedResult, helper: adapterReference
            )
            let constructor = JVMForeignMethod.constructor(of: name, parameters: captures.map { $0.1.type })
            program.closureClasses.append(generated)
            instructions.append(.inlineDefaultLambdaConstruction(constructor, captures: captures.map(\.1), destination: destination))
            return destination
        }
        let samDescriptor = "(" + String(repeating: objectType.descriptor, count: arity) + ")" + objectType.descriptor
        let instantiatedDescriptor = "(" + instantiatedInputs.map(\.descriptor).joined() + ")" + instantiatedResult.descriptor
        instructions.append(.invokeDynamic(
            name: "invoke",
            descriptor: "(" + captures.map { $0.1.type.descriptor }.joined() + ")" + functionInterface.descriptor,
            captures: captures.map(\.1),
            samDescriptor: samDescriptor,
            implementation: adapterReference,
            instantiatedDescriptor: instantiatedDescriptor,
            result: result
        ))
        if composable || program.sema.bindings.samUnderlyingFunctionType(for: id) != nil || program.sema.bindings.samInterfaceType(for: id) != nil {
            return try convert(result, to: functionInterface)
        }
        return destination == nil ? try convert(result, to: program.expressionType(id)) : result
    }
}

extension JVMFunctionBuilder {
    func implicitExtensionCall(_ symbol: SymbolID, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard program.extensionSymbols.contains(symbol), let signature = program.sema.symbols.functionSignature(for: symbol), signature.receiverType != nil,
              program.references[symbol] != nil || program.methods[symbol] != nil else { return nil }
        guard let receiver = implicitExtensionReceiver(id) else { throw fail("Missing implicit JVM extension receiver.", id) }
        let reference = program.references[symbol]
        let method = program.methods[symbol]
        let parameters = reference?.parameters ?? method!.parameters
        guard parameters.count == args.count + 1 else { throw fail("JVM extension argument count mismatch.", id) }
        var values = [try convert(receiver, to: parameters[0])]
        for (arg, type) in zip(args, parameters.dropFirst()) { values.append(try convert(requireValue(arg.expr), to: type)) }
        let resultType = reference?.result ?? method!.result
        let result = resultType == .unit ? nil : try value(program.expressionType(id))
        if let reference { instructions.append(.call(reference, values, result)) }
        else if let method { instructions.append(.foreignCall(method, receiver: try instance(id), arguments: values, result: result)) }
        return JVMIntrinsicResult(value: result)
    }
}
