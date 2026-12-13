import Foundation

extension JVMFunctionBuilder {
    func propertyToken(name: String, owner: String, signature: String, topLevel: Bool, mutable: Bool = false) throws -> JVMValue {
        let klass = try javaClass(.reference(owner, nullable: false))
        let methodSignature = try value(.string)
        if let paren = signature.firstIndex(of: "(") {
            instructions.append(.callableSignature(owner, String(signature[..<paren]), String(signature[paren...]), methodSignature))
        } else { instructions.append(.constant(.string(signature), methodSignature)) }
        let implementation = "kotlin/jvm/internal/" + (mutable ? "MutablePropertyReference" : "PropertyReference") + (topLevel ? "0Impl" : "1Impl")
        return try constructJDK(implementation, parameters: [klass.type, .string, .string, .int], arguments: [klass, constant(.string(name), .string), methodSignature, constant(.int(topLevel ? 1 : 0), .int)])
    }
    func delegateToken(_ symbol: SymbolID, plan: JVMClassPlan) throws -> JVMValue {
        if let field = plan.propertyTokens[symbol] {
            let token = try value(field.type); instructions.append(.getStatic(field, token)); return token
        }
        return try constant(.null, .reference("kotlin/reflect/KProperty", nullable: true))
    }
    func delegateThis(_ symbol: SymbolID) throws -> JVMValue {
        if program.sema.symbols.symbol(symbol)?.kind != .local, owner?.isFacade != true, let thisValue { return thisValue }
        return try constant(.null, .reference("java/lang/Object", nullable: true))
    }
    func delegateCall(_ symbol: SymbolID, delegate: JVMValue, arguments: [JVMValue]) throws -> JVMValue? {
        let parent = program.sema.symbols.parentSymbol(for: symbol)
        let ownerName = parent.flatMap { try? program.className($0) }
        let interfaceOwner: String? = switch ownerName {
        case "kotlin/properties/ReadOnlyProperty", "kotlin/properties/ReadWriteProperty": ownerName
        default: nil
        }
        let name = context.interner.resolve(program.sema.symbols.symbol(symbol)!.name)
        let operation: UInt64 = switch name {
        case "getValue": 1
        case "setValue": 2
        case "getVar": 3
        default: 0
        }
        let mapAccessorEntry = program.textLibraryMethods[symbol].flatMap {
            $0.method.owner == "kotlin/collections/MapAccessorsKt" ? $0 : nil
        }
        let foreignMethod = program.methods[symbol]
            ?? context.jvmImports?.method(for: symbol)
            ?? program.textLibraryMethods[symbol]?.method
        let foreignExtension = foreignMethod != nil && (
            program.extensionSymbols.contains(symbol)
                || context.jvmImports?.isExtension(symbol) == true
                || program.textLibraryMethods[symbol]?.extensionReceiver != nil
        )
        let reference = program.references[symbol]
        let plan = LeanJVMDelegateCallRoutingPlanner.authoritativePlan(.init(
            propertyInterface: interfaceOwner == nil ? 0 : (interfaceOwner == "kotlin/properties/ReadOnlyProperty" ? 1 : 2),
            operation: operation,
            mapAccessorsFacade: mapAccessorEntry != nil,
            argumentCount: arguments.count,
            foreignAvailable: foreignMethod != nil,
            foreignExtension: foreignExtension,
            foreignParameterCount: foreignMethod?.parameters.count ?? 0,
            foreignResultIsUnit: foreignMethod?.result == .unit,
            referenceAvailable: reference != nil,
            referenceParameterCount: reference?.parameters.count ?? 0,
            referenceResultIsUnit: reference?.result == .unit
        ))

        switch plan.route {
        case .interfaceGet:
            let ownerName = interfaceOwner!
            let object: JVMValueType = .reference("java/lang/Object", nullable: true)
            let token: JVMValueType = .reference("kotlin/reflect/KProperty", nullable: false)
            return try jdkCall(
                ownerName, name, [object, token], object,
                receiver: convert(delegate, to: .reference(ownerName, nullable: false)),
                arguments: Array(arguments.prefix(plan.abiArgumentCount)), interface: true
            )
        case .interfaceSet:
            let ownerName = interfaceOwner!
            let object: JVMValueType = .reference("java/lang/Object", nullable: true)
            let token: JVMValueType = .reference("kotlin/reflect/KProperty", nullable: false)
            return try jdkCall(
                ownerName, name, [object, token, object], .unit,
                receiver: convert(delegate, to: .reference(ownerName, nullable: false)),
                arguments: Array(arguments.prefix(plan.abiArgumentCount)), interface: true
            )
        // MapAccessorsKt methods are @InlineOnly in the official JVM stdlib.
        // Route through public implementations instead of the private facade methods.
        case .mapGet:
            let object: JVMValueType = .reference("java/lang/Object", nullable: true)
            let mapType: JVMValueType = .reference("java/util/Map", nullable: false)
            let map = try convert(delegate, to: mapType)
            let propertyName = try jdkCall(
                "kotlin/reflect/KCallable", "getName", [], .string,
                receiver: arguments[1], interface: true
            )!
            return try jdkCall(
                "kotlin/collections/MapsKt", "getOrImplicitDefaultNullable", [mapType, object], object,
                arguments: [map, propertyName]
            )
        case .mapSet:
            let object: JVMValueType = .reference("java/lang/Object", nullable: true)
            let mapType: JVMValueType = .reference("java/util/Map", nullable: false)
            let map = try convert(delegate, to: mapType)
            let propertyName = try jdkCall(
                "kotlin/reflect/KCallable", "getName", [], .string,
                receiver: arguments[1], interface: true
            )!
            _ = try jdkCall(
                "java/util/Map", "put", [object, object], object,
                receiver: map, arguments: [propertyName, arguments[2]], interface: true
            )
            return nil
        case .foreignMethod:
            guard let method = foreignMethod, plan.exactArity else {
                throw fail("Invalid JVM property delegate arguments.")
            }
            let inputs = (plan.prependDelegate ? [delegate] : []) + arguments
            guard inputs.count == plan.abiArgumentCount else {
                throw fail("Invalid JVM property delegate arguments.")
            }
            var args: [JVMValue] = []
            for (arg, type) in zip(inputs.prefix(plan.abiArgumentCount), method.parameters) {
                args.append(try convert(arg, to: type))
            }
            let result = plan.result == .value ? try value(method.result) : nil
            instructions.append(.foreignCall(
                method,
                receiver: method.isStatic ? nil : (
                    plan.prependDelegate
                        ? try enclosingInstance(parent!)
                        : try convert(delegate, to: .reference(method.owner, nullable: false))
                ),
                arguments: args,
                result: result
            ))
            return result
        case .functionReference:
            guard let reference else { throw fail("Unsupported JVM property delegate operator.") }
            let inputs = [delegate] + arguments
            var args: [JVMValue] = []
            for (arg, type) in zip(inputs.prefix(plan.abiArgumentCount), reference.parameters) {
                args.append(try convert(arg, to: type))
            }
            let result = plan.result == .value ? try value(reference.result) : nil
            instructions.append(.call(reference, args, result))
            return result
        case .invalidForeignArity:
            throw fail("Invalid JVM property delegate arguments.")
        case .invalidMapSetterArity:
            throw fail("Invalid JVM map property setter arguments.")
        case .unsupported:
            throw fail("Unsupported JVM property delegate operator.")
        }
    }
    func provideDelegate(_ initial: JVMValue, symbol: SymbolID, token: JVMValue) throws -> JVMValue {
        guard let method = program.sema.symbols.delegateProvideDelegateSymbol(for: symbol) else { return initial }
        guard let result = try delegateCall(method, delegate: initial, arguments: [delegateThis(symbol), token]) else { throw fail("JVM provideDelegate must return a delegate.") }
        return result
    }
    func readDelegate(_ delegate: JVMValue, symbol: SymbolID, token: JVMValue, type: JVMValueType) throws -> JVMValue {
        if program.isLazyDelegate(symbol) {
            return try jdkCall("kotlin/Lazy", "getValue", [], .reference("java/lang/Object", nullable: true), receiver: convert(delegate, to: .reference("kotlin/Lazy", nullable: false)), interface: true, resolved: type)!
        }
        guard let method = program.sema.symbols.delegateGetValueSymbol(for: symbol), let result = try delegateCall(method, delegate: delegate, arguments: [delegateThis(symbol), token]) else { throw fail("Missing JVM getValue operator.") }
        return try convert(result, to: type)
    }
    func writeDelegate(_ delegate: JVMValue, symbol: SymbolID, token: JVMValue, source: JVMValue) throws {
        guard let method = program.sema.symbols.delegateSetValueSymbol(for: symbol) else { throw fail("Missing JVM setValue operator.") }
        _ = try delegateCall(method, delegate: delegate, arguments: [delegateThis(symbol), token, source])
    }
    func checkLateinit(_ source: JVMValue, name: String) throws -> JVMValue {
        let missing = try constant(.null, source.type), initialized = try value(.boolean), end = label()
        instructions.append(.referenceCompare(.notEqual, source, missing, initialized))
        let errorLabel = label(); instructions.append(.jumpIfFalse(initialized, errorLabel)); jump(end); mark(errorLabel)
        let message = try constant(.string("lateinit property " + name + " has not been initialized"), .string)
        let error = try constructJDK("kotlin/UninitializedPropertyAccessException", parameters: [.string], arguments: [message])
        instructions.append(.throwValue(error)); terminated = true; mark(end)
        return source
    }
    func lateinitInitialized(_ receiver: ExprID) throws -> JVMValue? {
        guard case let .callableRef(objectID, _, _) = arena.expr(receiver), let symbol = program.sema.bindings.identifierSymbol(for: receiver), let property = program.properties[symbol], property.modifiers.contains(.lateinit), let field = property.field else { return nil }
        let stored = try value(field.type)
        if property.getter.isStatic { instructions.append(.getStatic(field, stored)) }
        else { instructions.append(.getField(field, try objectID.map(requireValue) ?? instance(receiver), stored)) }
        let result = try value(.boolean), missing = try constant(.null, field.type)
        instructions.append(.referenceCompare(.notEqual, stored, missing, result)); return result
    }
    func delegationIntrinsic(_ symbol: SemanticSymbol, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        let knownNames = KnownCompilerNames(interner: context.interner)
        guard symbol.fqName.count == 2, symbol.fqName[0] == knownNames.kotlin else { return nil }
        let name = context.interner.resolve(symbol.fqName[1])
        guard name == "lazy" || name == "lazyOf" else { return nil }
        let signature = program.sema.symbols.functionSignature(for: symbol.id)!
        let types = try signature.parameterTypes.map(program.type)
        let ordered = try arguments(args, binding: program.sema.bindings.callBinding(for: id), parameters: types, declarations: nil, id: id)
        return JVMIntrinsicResult(value: try jdkCall("kotlin/LazyKt", name, types, .reference("kotlin/Lazy", nullable: false), arguments: ordered.values))
    }
}

extension JVMFunctionBuilder {
    func specialLocal(_ id: ExprID, name: InternedString, mutable: Bool, initializer: ExprID?, delegated: Bool, late: Bool) throws {
        guard scopes.last?[name] == nil, let symbol = program.sema.bindings.identifierSymbol(for: id), let semantic = program.sema.symbols.propertyType(for: symbol) else { throw fail("Missing JVM local property binding.", id) }
        let type = try program.type(semantic)
        let placeholder = try value(type)
        var local = Local(value: placeholder, mutable: mutable, symbol: symbol)
        if delegated {
            guard let initializer else { throw fail("Missing JVM delegate initializer.", id) }
            let initial = try requireValue(initializer)
            let token: JVMValue
            if !program.needsDelegateToken(symbol) { token = try constant(.null, .reference("kotlin/reflect/KProperty", nullable: true)) }
            else { token = try propertyToken(name: context.interner.resolve(name), owner: owner?.name ?? program.facadeName, signature: "<local>", topLevel: true, mutable: mutable) }
            let stored = try provideDelegate(initial, symbol: symbol, token: token)
            let object: JVMValueType = .reference("java/lang/Object", nullable: true)
            let cell = try value(.reference("[Ljava/lang/Object;", nullable: false)), count = try constant(.int(2), .int)
            instructions.append(.newArray(object, count: count, result: cell))
            instructions.append(.arraySet(cell, try constant(.int(0), .int), try convert(stored, to: object)))
            instructions.append(.arraySet(cell, try constant(.int(1), .int), try convert(token, to: object)))
            local.cell = cell; local.delegateSymbol = symbol
        } else if late {
            guard type.referenceName != nil, mutable else { throw fail("JVM lateinit requires a mutable reference local.", id) }
            let element = try erasedLocalStorageType(semantic)
            let cell = try value(.reference("[" + element.descriptor, nullable: false)), count = try constant(.int(1), .int)
            instructions.append(.newArray(element, count: count, result: cell))
            local.cell = cell; local.lateName = context.interner.resolve(name)
        }
        scopes[scopes.count - 1][name] = local
    }
    func localDelegate(_ local: Local) throws -> (JVMValue, JVMValue) {
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let delegate = try value(object), token = try value(.reference("kotlin/reflect/KProperty", nullable: true))
        instructions.append(.arrayGet(local.cell!, try constant(.int(0), .int), delegate))
        let rawToken = try value(object)
        instructions.append(.arrayGet(local.cell!, try constant(.int(1), .int), rawToken)); instructions.append(.copy(rawToken, token))
        return (delegate, token)
    }
}
