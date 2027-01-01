import Foundation

extension JVMProgramBuilder {
    func classTokenType(_ type: TypeID) throws -> JVMValueType {
        if case let .classType(t) = sema.types.kind(of: type) {
            let name = try className(t.classSymbol)
            let builtins: [String: JVMValueType] = ["kotlin/Byte": .byte, "kotlin/Short": .short, "kotlin/Char": .char, "kotlin/UInt": .uint, "kotlin/ULong": .ulong, "kotlin/UByte": .ubyte, "kotlin/UShort": .ushort, "kotlin/Int": .int, "kotlin/Long": .long, "kotlin/Float": .float, "kotlin/Double": .double, "kotlin/Boolean": .boolean, "kotlin/String": .string, "kotlin/Any": .reference("java/lang/Object", nullable: false), "kotlin/Unit": .reference("kotlin/Unit", nullable: false)]
            if let value = builtins[name] { return value }
        }
        return try self.type(type)
    }
}

/// The javaClass property is static-type sensitive for the eight real JVM
/// primitives. Generic, nullable, unsigned and other value class receivers
/// instead use the ordinary Object.getClass path even if their physical
/// representation happens to be a primitive.
func jvmPrimitiveJavaClassType(_ semantic: TypeID?, types: TypeSystem) -> JVMValueType? {
    guard let semantic, case let .primitive(primitive, .nonNull) = types.kind(of: semantic) else { return nil }
    switch primitive {
    case .byte: return .byte
    case .short: return .short
    case .int: return .int
    case .long: return .long
    case .float: return .float
    case .double: return .double
    case .boolean: return .boolean
    case .char: return .char
    default: return nil
    }
}

extension JVMFunctionBuilder {
    func staticPrimitiveJavaClassProperty(_ id: ExprID, receiver: ExprID) throws -> JVMValue? {
        let sema = program.sema
        guard !arena.isExplicitCall(id),
              let selected = sema.bindings.callBinding(for: id)?.chosenCallee ?? sema.bindings.identifierSymbol(for: id),
              let declaration = sema.symbols.symbol(sema.symbols.accessorOwnerProperty(for: selected) ?? selected)
        else { return nil }
        let name = declaration.fqName.map(context.interner.resolve)
        let canonical = ["kotlin", "jvm", "javaClass"]
        guard name == canonical || name == canonical + ["$get"],
              let primitive = jvmPrimitiveJavaClassType(sema.bindings.exprType(for: receiver), types: sema.types)
        else { return nil }
        // Receiver evaluation can have side effects even though only its
        // static type determines the resulting primitive class literal.
        _ = try requireValue(receiver)
        return try javaClass(primitive)
    }

    func runtimeClass(of source: JVMValue) throws -> JVMValue {
        let receiver = try convert(source, to: .reference("java/lang/Object", nullable: false))
        return try jdkCall("java/lang/Object", "getClass", [], .reference("java/lang/Class", nullable: false), receiver: receiver)!
    }

    func lazyGetValueReference(_ id: ExprID, receiver: ExprID?, unbound: Bool) throws -> JVMValue {
        guard let function = functionType(id), function.contextReceivers.isEmpty,
              let binding = program.sema.bindings.callableReferenceBinding(for: id),
              binding.boundContextParameterTypes.isEmpty,
              let signature = program.sema.symbols.functionSignature(for: binding.chosenCallee) else {
            throw fail("Missing JVM Lazy.getValue callable reference shape.", id)
        }
        let boundReceiver = unbound ? nil : try receiver.map(requireValue) ?? instance(id)
        let lazyType = JVMValueType.reference("kotlin/Lazy", nullable: false)
        var captures: [JVMValue] = []
        if let boundReceiver { captures.append(try convert(boundReceiver, to: lazyType)) }
        let inputTypes = try ([function.receiver].compactMap { $0 } + function.params).map(program.type)
        guard !inputTypes.isEmpty else { throw fail("Missing JVM Lazy.getValue receiver input.", id) }
        let resultType = try program.type(function.returnType)
        let arity = inputTypes.count + (function.isSuspend ? 1 : 0)
        let isSuspendConversion = !signature.isSuspend && function.isSuspend
        guard arity <= 22 else { throw fail("JVM Lazy.getValue reference arity exceeds 22.", id) }
        let number = program.nextClosure
        program.nextClosure += 1
        let container = owner?.name ?? program.facadeName
        let helperRef = JVMFunctionReference(
            name: "$lazyGetValueReference" + String(number),
            parameters: captures.map(\.type) + inputTypes,
            result: resultType,
            owner: container,
            ownerIsInterface: owner?.isInterface == true
        )
        let helper = JVMFunctionBuilder(
            program: program,
            declaration: FunDecl(range: arena.exprRange(id)!, name: context.interner.intern(helperRef.name), modifiers: [], body: .unit),
            reference: helperRef,
            owner: owner
        )
        helper.isStaticBody = true
        helper.isSuspendBody = function.isSuspend
        let values = try helperRef.parameters.map { try helper.value($0) }
        let lazyReceiver = try helper.convert(values[0], to: lazyType)
        guard let result = try helper.jdkCall(
            "kotlin/Lazy", "getValue", [], .reference("java/lang/Object", nullable: true),
            receiver: lazyReceiver, interface: true, resolved: resultType == .unit ? nil : resultType
        ) else { throw fail("JVM Lazy.getValue callable reference returned no value.", id) }
        helper.instructions.append(.returnValue(resultType == .unit ? nil : result))
        program.syntheticFunctions[container, default: []].append(helper.finish())
        program.functionArities.insert(arity)
        let name = container + "$LazyGetValueReference" + String(number)
        var closure = try program.closureClass(
            name,
            captures: captures.enumerated().map { ("capture\($0.offset)", $0.element.type) },
            inputs: inputTypes,
            result: resultType,
            helper: helperRef,
            suspend: function.isSuspend,
            superclass: "kotlin/jvm/internal/" + (isSuspendConversion ? "AdaptedFunctionReference" : "FunctionReferenceImpl")
        )
        var flags: Int32 = 1
        if isSuspendConversion { flags |= 4 }
        try initializeReferenceSuperclass(
            &closure,
            arity: arity,
            bound: boundReceiver,
            sourceOwner: "kotlin/LazyKt",
            sourceName: "getValue",
            sourceDescriptor: "(Lkotlin/Lazy;Ljava/lang/Object;Lkotlin/reflect/KProperty;)Ljava/lang/Object;",
            flags: flags
        )
        program.closureClasses.append(closure)
        let object = try constructJDK(name, parameters: captures.map(\.type), arguments: captures)
        return try convert(object, to: program.expressionType(id))
    }

    func javaClass(_ type: JVMValueType) throws -> JVMValue {
        let classType: JVMValueType = .reference("java/lang/Class", nullable: false)
        let wrappers: [JVMValueType: String] = [.byte: "Byte", .short: "Short", .char: "Character", .int: "Integer", .long: "Long", .float: "Float", .double: "Double", .boolean: "Boolean", .unit: "Void"]
        if let wrapper = wrappers[type] {
            return try loadStatic(JVMField(owner: "java/lang/" + wrapper, name: "TYPE", type: classType, access: 0x19))
        }
        let result = try value(classType)
        instructions.append(.classLiteral(type.unsignedName ?? type.referenceName!, result))
        return result
    }

    private func javaClassForClassReference(_ id: ExprID, receiver: ExprID?) throws -> JVMValue {
        guard let semantic = program.sema.bindings.classRefTargetType(for: id) else {
            throw fail("Missing JVM class literal type.", id)
        }
        if program.sema.bindings.boundClassRefExprs.contains(id), let receiver {
            return try runtimeClass(of: requireValue(receiver))
        }
        if let token = try runtimeReifiedToken(semantic) { return token.klass }
        if let name = program.reifiedUse(semantic) {
            let klass = try value(.reference("java/lang/Class", nullable: false))
            instructions.append(.reifiedOperation(4, name, nil, klass))
            return klass
        }
        let token = try program.classTokenType(program.specialized(semantic))
        guard program.isReifiedParameter(semantic) else { return try javaClass(token) }
        return try javaClass(token == .unit ? .reference("kotlin/Unit", nullable: false) : token.boxedCarrier)
    }

    private func throwableJDKReferenceMethod(for symbol: SymbolID) -> JVMForeignMethod? {
        guard let info = program.sema.symbols.symbol(symbol), info.fqName.count == 3,
              context.interner.resolve(info.fqName[0]) == "kotlin",
              context.interner.resolve(info.fqName[1]) == "Throwable",
              context.interner.resolve(info.fqName[2]) == "getSuppressed"
        else { return nil }
        var method = JVMForeignMethod(
            owner: "java/lang/Throwable",
            name: "getSuppressed",
            descriptor: "()[Ljava/lang/Throwable;",
            parameters: [],
            result: .reference("[Ljava/lang/Throwable;", nullable: false),
            isStatic: false,
            isInterface: false,
            isAbstract: false
        )
        method.isFinal = true
        return method
    }

    private func reflectionHierarchyMethodName(for symbol: SymbolID) -> String? {
        guard let info = program.sema.symbols.symbol(symbol) else { return nil }
        let path = info.fqName.map(context.interner.resolve)
        guard path.count == 4, Array(path.prefix(3)) == ["kotlin", "reflect", "full"],
              ["isSubclassOf", "isSuperclassOf"].contains(path[3])
        else { return nil }
        return path[3]
    }

    func reflectionHierarchyPropertyName(at id: ExprID, spelling: InternedString) -> String? {
        let sema = program.sema
        if let selected = sema.bindings.identifierSymbol(for: id) ?? sema.bindings.callBinding(for: id)?.chosenCallee {
            let symbol = sema.symbols.propertySymbol(forAccessor: selected)
                ?? sema.symbols.accessorOwnerProperty(for: selected)
                ?? selected
            if let info = sema.symbols.symbol(symbol) {
                let path = info.fqName.map(context.interner.resolve)
                if path == ["kotlin", "reflect", "full", "superclasses"] { return "superclasses" }
                if path == ["kotlin", "reflect", "KClass", "supertypes"] { return "supertypes" }
                if info.kind == .backingField || info.kind == .property
                    || sema.symbols.propertySymbol(forAccessor: selected) != nil
                    || sema.symbols.accessorOwnerProperty(for: selected) != nil { return nil }
            }
        }
        guard let range = arena.exprRange(id), let file = program.ast.file(for: range.start.file) else { return nil }
        for imported in file.imports where imported.alias == spelling && !imported.isWildcard {
            if imported.path.map(context.interner.resolve) == ["kotlin", "reflect", "full", "superclasses"] {
                return "superclasses"
            }
        }
        return nil
    }

    func reflectionHierarchyPropertyValue(
        _ property: String,
        receiver: JVMValue,
        resolved: JVMValueType?
    ) throws -> JVMValue? {
        let kClass = JVMValueType.reference("kotlin/reflect/KClass", nullable: false)
        let list = JVMValueType.reference("java/util/List", nullable: false)
        switch property {
        case "superclasses":
            return try jdkCall(
                "kotlin/reflect/full/KClasses", "getSuperclasses", [kClass], list,
                arguments: [try convert(receiver, to: kClass)], resolved: resolved
            )
        case "supertypes":
            return try jdkCall(
                "kotlin/reflect/KClass", "getSupertypes", [], list,
                receiver: try convert(receiver, to: kClass), interface: true, resolved: resolved
            )
        default:
            return nil
        }
    }

    private func reflectionHierarchyJVMMethod(_ name: String?) -> JVMForeignMethod? {
        guard let name else { return nil }
        let kClass = JVMValueType.reference("kotlin/reflect/KClass", nullable: false)
        return JVMForeignMethod(
            owner: "kotlin/reflect/full/KClasses",
            name: name,
            descriptor: "(Lkotlin/reflect/KClass;Lkotlin/reflect/KClass;)Z",
            parameters: [kClass, kClass],
            result: .boolean,
            isStatic: true,
            isInterface: false,
            isAbstract: false
        )
    }

    private func catalogExtensionPropertyReference(
        _ id: ExprID, symbol: SymbolID, receiver: ExprID?, unbound: Bool
    ) throws -> JVMValue? {
        let sema = program.sema
        let property = sema.symbols.propertySymbol(forAccessor: symbol)
            ?? sema.symbols.accessorOwnerProperty(for: symbol) ?? symbol
        guard let accessor = sema.symbols.extensionPropertyGetterAccessor(for: property),
              let method = program.textLibraryProperties[property], method.isStatic,
              method.parameters.count == 1, let receiverType = method.parameters.first,
              let declaration = program.declarationIDsBySymbol[property]?.compactMap({ id -> PropertyDecl? in
                  guard case let .propertyDecl(value) = arena.decl(id) else { return nil }
                  return value
              }).first,
              !declaration.isVar, declaration.contextReceivers.isEmpty else { return nil }
        let bound = unbound ? nil : try receiver.map(requireValue) ?? implicitExtensionReceiver(id)
        guard unbound || bound != nil else { throw fail("Missing JVM extension property reference receiver.", id) }
        let captures = try bound.map { [("bound", try convert($0, to: receiverType))] } ?? []
        let number = program.nextClosure
        program.nextClosure += 1
        let container = owner?.name ?? program.facadeName
        let name = container + "$ExtensionPropertyReference" + String(number)
        let helperRef = JVMFunctionReference(
            name: "$extensionPropertyGet" + String(number), parameters: [receiverType],
            result: method.result, owner: container, ownerIsInterface: owner?.isInterface == true
        )
        let helper = JVMFunctionBuilder(
            program: program,
            declaration: FunDecl(range: declaration.range, name: declaration.name, modifiers: [], body: .unit),
            reference: helperRef, owner: owner
        )
        helper.isStaticBody = true
        let input = try helper.value(receiverType)
        let result: JVMValue
        if program.inlineDeclarations[accessor] != nil {
            let arguments = sema.bindings.callableReferenceBinding(for: id)?.substitutedTypeArguments ?? []
            let binding = CallBinding(chosenCallee: accessor, substitutedTypeArguments: arguments, parameterMapping: [:])
            guard let value = try helper.inlineBoundCall([], binding: binding, receiverValue: input,
                                                         id: id, expectedResult: method.result)?.value else {
                throw fail("JVM inline extension property reference requires a value.", id)
            }
            result = value
        } else {
            result = try helper.value(method.result)
            helper.instructions.append(.foreignCall(method, receiver: nil, arguments: [input], result: result))
        }
        helper.instructions.append(.returnValue(result))
        program.syntheticFunctions[container, default: []].append(helper.finish())

        let arity = unbound ? 1 : 0
        let superclass = "kotlin/jvm/internal/PropertyReference" + String(arity) + "Impl"
        var adapter = try program.closureClass(
            name, captures: captures.map { ($0.0, $0.1.type) }, inputs: unbound ? [receiverType] : [],
            result: method.result, helper: helperRef, superclass: superclass
        )
        // Stock Kotlin emits a get override; the owned runtime also provides
        // an invoke implementation that may bypass get, so emit both.
        var get = adapter.functions[1]
        get.reference = JVMFunctionReference(name: "get", parameters: get.reference.parameters, result: get.reference.result)
        adapter.functions.append(get)
        var ctor = adapter.functions[0]
        var slot = ctor.locals.map { $0.slot + $0.type.width }.max() ?? 1
        func temporary(_ type: JVMValueType) -> JVMValue {
            let local = JVMValue(slot: slot, type: type)
            slot += type.width
            ctor.locals.append(local)
            return local
        }
        let klass = temporary(.reference("java/lang/Class", nullable: false))
        let sourceName = temporary(.string), signature = temporary(.string), flags = temporary(.int)
        var ctorCode: [JVMInstruction] = [
            .classLiteral(method.owner, klass),
            .constant(.string(context.interner.resolve(declaration.name)), sourceName),
            .callableSignature(method.owner, method.name, method.descriptor, signature),
            .constant(.int(1), flags),
        ]
        var args = [klass, sourceName, signature, flags]
        if bound != nil {
            let boxed = temporary(.reference("java/lang/Object", nullable: true))
            ctorCode.append(.copy(ctor.locals[1], boxed))
            args.insert(boxed, at: 0)
        }
        let superInit = JVMForeignMethod(
            owner: superclass, name: "<init>", descriptor: "(" + args.map { $0.type.descriptor }.joined() + ")V",
            parameters: args.map(\.type), result: .unit, isStatic: false, isInterface: false, isAbstract: false
        )
        ctorCode.append(.foreignCall(superInit, receiver: ctor.locals[0], arguments: args, result: nil))
        ctor.instructions = ctorCode + Array(ctor.instructions.dropFirst())
        adapter.functions[0] = ctor
        program.functionArities.insert(arity)
        program.closureClasses.append(adapter)
        let instance = try constructJDK(name, parameters: captures.map { $0.1.type }, arguments: captures.map { $0.1 })
        return try convert(instance, to: program.expressionType(id))
    }

    func reflectionReference(_ id: ExprID, receiver: ExprID?, member: InternedString) throws -> JVMValue {
        if context.interner.resolve(member) == "class" {
            let klass = try javaClassForClassReference(id, receiver: receiver)
            return try jdkCall("kotlin/jvm/internal/Reflection", "getOrCreateKotlinClass", [klass.type], .reference("kotlin/reflect/KClass", nullable: false), arguments: [klass])!
        }
        guard let symbol = program.sema.bindings.callableReferenceBinding(for: id)?.chosenCallee ?? program.sema.bindings.identifierSymbol(for: id) else { throw fail("Missing JVM callable reference binding.", id) }
        let reflectionHierarchyName = reflectionHierarchyMethodName(for: symbol)
        guard !program.sema.composableFunctions.contains(symbol) else { throw fail("JVM @Composable callable references are unsupported.", id) }
        if isStdlibLazyGetValue(symbol) {
            return try lazyGetValueReference(id, receiver: receiver, unbound: program.sema.bindings.isUnboundCallableRef(id))
        }
        if let local = program.localFunctions[symbol] {
            return try localFunctionReference(id, symbol: symbol, receiver: receiver, plan: local)
        }
        let unbound = program.sema.bindings.isUnboundCallableRef(id)
        if let reference = try resultMemberReference(id, symbol: symbol, receiver: receiver, unbound: unbound) {
            return reference
        }
        if let property = propertyBinding(id) {
            let extensionProperty = property.kotlinReceiver != nil
            let bound = extensionProperty
                ? (unbound ? nil : try receiver.map(requireValue) ?? instance(id))
                : (property.getter.isStatic || unbound ? nil : try receiver.map(requireValue) ?? instance(id))
            let arity = unbound && (!property.getter.isStatic || extensionProperty) ? 1 : 0
            let name = "kotlin/jvm/internal/" + (property.setter == nil ? "PropertyReference" : "MutablePropertyReference") + String(arity) + "Impl"
            let klass = try javaClass(.reference(property.getter.owner, nullable: false))
            var args: [JVMValue] = []
            var params: [JVMValueType] = []
            if let bound { params.append(.reference("java/lang/Object", nullable: true)); args.append(try convert(bound, to: params[0])) }
            params += [klass.type, .string, .string, .int]
            let signature = try value(.string)
            instructions.append(.callableSignature(property.getter.owner, property.getter.name, property.getter.descriptor, signature))
            args += [klass, try constant(.string(property.name), .string), signature, try constant(.int(property.getter.isStatic ? 1 : 0), .int)]
            return try constructJDK(name, parameters: params, arguments: args)
        }
        if let reference = try catalogExtensionPropertyReference(id, symbol: symbol, receiver: receiver, unbound: unbound) {
            return reference
        }
        let inlineOnly = program.inlineDeclarations[symbol]?.annotations.contains {
            KnownCompilerAnnotation.inlineOnly.matches($0.name)
        } == true
        if inlineOnly
            || program.sema.symbols.functionSignature(for: symbol)?.reifiedTypeParameterIndices.isEmpty == false {
            return try inlinedReference(id, symbol: symbol, receiver: receiver, unbound: unbound)
        }
        if let text = try textReference(id, symbol: symbol, receiver: receiver, unbound: unbound) { return text }
        let binding = program.sema.bindings.callableReferenceBinding(for: id)
        let enumReference = isEnumFunctionReference(symbol)
        if binding != nil || enumReference, let function = functionType(id),
           let signature = program.sema.symbols.functionSignature(for: symbol) {
            let unitConversion = try program.type(function.returnType) == .unit && program.type(signature.returnType) != .unit
            let adapted = binding?.isCallableReferenceAdapter == true || function.isSuspend != signature.isSuspend || unitConversion
            if adapted || enumReference {
                return try adaptedReference(
                    id, symbol: symbol, receiver: receiver, unbound: unbound, isAdapted: adapted
                )
            }
        }
        let sourceBacked = program.textLibraryMethods[symbol].flatMap { $0.adaptation == nil ? $0 : nil }
        let collectionMethod = program.collectionInterfaceMethods[symbol]
        let supportedCollectionReference = collectionMethod?.owner == "java/util/Map" && collectionMethod?.name == "putIfAbsent"
        let method = program.methods[symbol] ?? (supportedCollectionReference ? collectionMethod : nil) ?? context.jvmImports?.method(for: symbol) ?? sourceBacked?.method ?? reflectionHierarchyJVMMethod(reflectionHierarchyName) ?? throwableJDKReferenceMethod(for: symbol)
        let ref = program.references[symbol]
        guard method != nil || ref != nil else { throw fail("Unsupported JVM callable reference target.", id) }
        let constructor = method?.isConstructor == true
        let isExtension = program.extensionSymbols.contains(symbol) || context.jvmImports?.extensionSymbols.contains(symbol) == true || sourceBacked?.extensionReceiver != nil || reflectionHierarchyName != nil
        let ownerName = ref?.owner ?? method!.owner
        let valueMember = ref == nil && method?.isStatic == true && method?.kotlinFunction?.valueMemberParameterDescriptors != nil
        let staticTarget = !valueMember && (ref != nil || method?.isStatic == true)
        var bound = !unbound && !constructor && (!staticTarget || isExtension) ? try receiver.map(requireValue) ?? instance(id) : nil
        if valueMember, let captured = bound, let method {
            bound = try convert(captured, to: .reference(method.owner, nullable: false))
        }
        let params = ref?.parameters ?? (valueMember ? Array(method!.parameters.dropFirst()) : method!.parameters)
        let suspended = ref?.isSuspend ?? method?.isSuspend ?? false
        let arity = params.count + (!staticTarget && !constructor && bound == nil ? 1 : 0) - (staticTarget && isExtension && bound != nil ? 1 : 0) + (suspended ? 1 : 0)
        guard arity <= 22 else { throw fail("JVM callable reference arity exceeds 22.", id) }
        let targetName = ref?.name ?? method!.name
        let name = constructor || targetName == "constructor-impl" ? "<init>"
            : program.sema.symbols.symbol(symbol).map { context.interner.resolve($0.name) } ?? targetName.components(separatedBy: "$unsigned$")[0]
        if let ref, isExtension, !suspended,
           ref.owner == program.facadeName,
           program.sema.symbols.symbol(symbol)?.visibility == .private,
           let function = functionType(id), function.contextReceivers.isEmpty,
           let direct = try privateFacadeExtensionReference(
               id, target: ref, name: name, bound: bound, function: function
           )
        {
            return direct
        }
        if let ref, !suspended, bound == nil, ref.parameters.count == arity,
           let expected = program.sema.bindings.nominalFunctionExpectedTypes[id],
           case let .classType(nominal) = program.sema.types.kind(of: expected),
           try JVMClasspathIndex.callableReferenceSupertype(nominal, sema: program.sema, ctx: context) != nil {
            let generated = program.facadeName + "$Reference" + String(program.nextClosure)
            program.nextClosure += 1
            var direct = try program.closureClass(
                generated, captures: [], inputs: ref.parameters, result: ref.result,
                helper: ref, superclass: "kotlin/jvm/internal/FunctionReferenceImpl"
            )
            try initializeReferenceSuperclass(
                &direct, arity: arity, bound: nil, sourceOwner: ownerName, sourceName: name,
                signatureName: targetName, sourceDescriptor: ref.descriptor, flags: 1
            )
            program.functionArities.insert(arity)
            program.closureClasses.append(direct)
            return try constructJDK(generated, parameters: [], arguments: [])
        }
        let signature = try value(.string)
        instructions.append(.callableSignature(ownerName, targetName, ref?.descriptor ?? method!.descriptor, signature))
        let klass = try javaClass(.reference(ownerName, nullable: false))
        var values = [try constant(.int(Int32(arity)), .int)]
        var types: [JVMValueType] = [.int]
        if let bound { let object: JVMValueType = .reference("java/lang/Object", nullable: true); types.append(object); values.append(try convert(bound, to: object)) }
        types += [klass.type, .string, .string, .int]
        values += [klass, try constant(.string(name), .string), signature, try constant(.int(staticTarget ? 1 : 0), .int)]
        let number = program.nextClosure; program.nextClosure += 1
        let generated = program.facadeName + "$Reference" + String(number)
        program.functionArities.insert(arity)
        let receiverType: JVMValueType = .reference(generated, nullable: false)
        let own = JVMValue(slot: 0, type: receiverType)
        var locals = [own], slot = 1
        for type in types { locals.append(JVMValue(slot: slot, type: type)); slot += type.width }
        let superMethod = JVMForeignMethod.constructor(of: "kotlin/jvm/internal/FunctionReferenceImpl", parameters: types)
        let ctor = program.rawFunction(generated, name: "<init>", parameters: types, result: .unit, access: 1, locals: locals, instructions: [.foreignCall(superMethod, receiver: own, arguments: Array(locals.dropFirst()), result: nil), .returnValue(nil)], constructor: true)
        let b = JVMFunctionBuilder(program: program, declaration: FunDecl(range: arena.exprRange(id)!, name: context.interner.intern("invoke"), modifiers: [], body: .unit), reference: JVMFunctionReference(name: "invoke", parameters: Array(repeating: .reference("java/lang/Object", nullable: true), count: arity), result: .reference("java/lang/Object", nullable: true)))
        b.thisValue = try b.value(receiverType)
        let inputs = try b.reference.parameters.map { try b.value($0) }
        let array = try b.objectArray(suspended ? Array(inputs.dropLast()) : inputs)
        let start = b.label(), end = b.label(), handler = b.label()
        b.mark(start)
        let returned: JVMValue
        if suspended {
            returned = try b.jdkCall("kotlin/reflect/full/KCallables", "callSuspend", [.reference("kotlin/reflect/KCallable", nullable: false), array.type, .reference("kotlin/coroutines/Continuation", nullable: false)], b.reference.result, arguments: [b.thisValue!, array, inputs.last!])!
        } else {
            returned = try b.jdkCall("kotlin/reflect/KCallable", "call", [array.type], b.reference.result, receiver: b.thisValue, arguments: [array], interface: true)!
        }
        b.mark(end)
        b.instructions.append(.returnValue(returned))
        let exception = try b.value(.reference("java/lang/reflect/InvocationTargetException", nullable: false))
        b.instructions.append(.exceptionHandler(handler, exception, preserving: []))
        let cause = try b.jdkCall("java/lang/reflect/InvocationTargetException", "getCause", [], .reference("java/lang/Throwable", nullable: false), receiver: exception)!
        b.instructions.append(.throwValue(cause))
        b.handlers.append(JVMExceptionHandler(start: start, end: end, handler: handler, type: "java/lang/reflect/InvocationTargetException"))
        var invoke = b.finish(); invoke.owner = generated; invoke.access = 0x11; invoke.parameterCount = arity + 1
        let declaration = program.rawClass(generated, superclass: "kotlin/jvm/internal/FunctionReferenceImpl",
                                           interfaces: ["kotlin/jvm/functions/Function" + String(arity)],
                                           access: 0x1031, functions: [ctor, invoke])
        program.closureClasses.append(declaration)
        return try constructJDK(generated, parameters: types, arguments: values)
    }
    private func privateFacadeExtensionReference(
        _ id: ExprID, target: JVMFunctionReference, name: String,
        bound: JVMValue?, function: FunctionType
    ) throws -> JVMValue? {
        guard let targetOwner = target.owner else { return nil }
        let captures = [bound].compactMap { $0 }
        let inputTypes = try ([function.receiver].compactMap { $0 } + function.params).map(program.type)
        let parameterTypes = captures.map(\.type) + inputTypes
        guard parameterTypes.count == target.parameters.count, !function.isSuspend else { return nil }
        let resultType = try program.type(function.returnType)
        let number = program.nextClosure
        program.nextClosure += 1
        let adapter = JVMFunctionReference(
            name: "$privateExtensionReference" + String(number),
            parameters: parameterTypes, result: resultType, owner: targetOwner
        )
        let body = JVMFunctionBuilder(
            program: program,
            declaration: FunDecl(
                range: arena.exprRange(id)!, name: context.interner.intern(adapter.name),
                modifiers: [], body: .unit
            ),
            reference: adapter, owner: nil
        )
        body.isStaticBody = true
        let inputs = try parameterTypes.map { try body.value($0) }
        let arguments = try zip(inputs, target.parameters).map { try body.convert($0, to: $1) }
        let returned = target.result == .unit ? nil : try body.value(target.result)
        body.instructions.append(.call(target, arguments, returned))
        body.instructions.append(.returnValue(resultType == .unit ? nil : try returned.map {
            try body.convert($0, to: resultType)
        }))
        var bridge = body.finish()
        // The generated callable class is in the same JVM package. Keep the
        // target private and the adapter package-private and Java-source-hidden.
        bridge.access = 0x1008 // ACC_SYNTHETIC | ACC_STATIC
        program.syntheticFunctions[targetOwner, default: []].append(bridge)

        let className = targetOwner + "$Reference" + String(number)
        var generated = try program.closureClass(
            className, captures: captures.enumerated().map { ("capture" + String($0.offset), $0.element.type) },
            inputs: inputTypes, result: resultType, helper: adapter,
            superclass: "kotlin/jvm/internal/FunctionReferenceImpl"
        )
        try initializeReferenceSuperclass(
            &generated, arity: inputTypes.count, bound: bound,
            sourceOwner: targetOwner, sourceName: name, signatureName: target.name,
            sourceDescriptor: target.descriptor, flags: 1
        )
        program.functionArities.insert(inputTypes.count)
        program.closureClasses.append(generated)
        return try constructJDK(className, parameters: captures.map(\.type), arguments: captures)
    }

    func objectArray(_ values: [JVMValue]) throws -> JVMValue {
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let result = try value(.reference("[Ljava/lang/Object;", nullable: false)), count = try constant(.int(Int32(values.count)), .int)
        instructions.append(.newArray(object, count: count, result: result))
        for (i, element) in values.enumerated() { instructions.append(.arraySet(result, try constant(.int(Int32(i)), .int), try convert(element, to: object))) }
        return result
    }
    func reflectionCallArgumentArray(_ args: [CallArgument], spreadFlags: [Bool]) throws -> JVMValue {
        guard spreadFlags.contains(true) else {
            return try objectArray(args.map { try requireValue($0.expr) })
        }

        let list = try constructJDK("java/util/ArrayList")
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let objectArrayType: JVMValueType = .reference("[Ljava/lang/Object;", nullable: false)
        let collection: JVMValueType = .reference("java/util/Collection", nullable: false)
        let listType: JVMValueType = .reference("java/util/List", nullable: false)
        for (argument, spread) in zip(args, spreadFlags) {
            let value = try requireValue(argument.expr)
            if spread {
                let array = try convert(value, to: objectArrayType)
                let elements = try jdkCall("java/util/Arrays", "asList", [objectArrayType], listType, arguments: [array])!
                _ = try jdkCall("java/util/ArrayList", "addAll", [collection], .boolean, receiver: list, arguments: [elements])!
            } else {
                _ = try jdkCall("java/util/ArrayList", "add", [object], .boolean, receiver: list, arguments: [try convert(value, to: object)])!
            }
        }
        let empty = try objectArray([])
        return try jdkCall("java/util/ArrayList", "toArray", [empty.type], empty.type, receiver: list, arguments: [empty])!
    }

    private func catalogReflectionInterface(of member: SemanticSymbol) throws -> (id: SymbolID, name: String)? {
        let symbols = program.sema.symbols
        guard !context.options.stdlibOnly,
              let file = member.declSite?.start.file, context.jvmStdlibDeclarationFiles.contains(file),
              let parent = symbols.parentSymbol(for: member.id),
              let nominal = symbols.symbol(parent), nominal.kind == .interface, nominal.declSite?.start.file == file
        else { return nil }
        let owner = try program.className(parent)
        guard context.jvmImports?.hasClassFile(owner) != true else { return nil }
        return (parent, owner)
    }

    private func catalogPropertyAccessor(_ id: ExprID, receiver: ExprID) throws -> JVMIntrinsicResult? {
        let sema = program.sema
        guard let selected = sema.bindings.identifierSymbol(for: id) ?? sema.bindings.callBinding(for: id)?.chosenCallee
        else { return nil }
        let symbol = sema.symbols.propertySymbol(forAccessor: selected)
            ?? sema.symbols.accessorOwnerProperty(for: selected) ?? selected
        guard let property = sema.symbols.symbol(symbol), property.kind == .property,
              let declaring = try catalogReflectionInterface(of: property),
              let result = sema.symbols.propertyType(for: symbol)
        else { return nil }
        if declaring.id == sema.types.kClassInterfaceSymbol {
            guard try program.type(result).referenceName == "java/util/List" else { return nil }
        } else if declaring.id != sema.types.kCallableInterfaceSymbol {
            guard case let .classType(accessor) = sema.types.kind(of: result),
                  sema.symbols.parentSymbol(for: accessor.classSymbol) == declaring.id,
                  sema.symbols.symbol(accessor.classSymbol)?.kind == .interface
            else { return nil }
        }
        let owner = declaring.name
        let name = context.interner.resolve(property.name)
        let booleanIs = name.hasPrefix("is") && name.dropFirst(2).first?.isUppercase == true
        let method = try program.explicitAccessorJvmName(for: symbol, target: "get")
            ?? (booleanIs ? name : "get" + name.prefix(1).uppercased() + name.dropFirst())
        return JVMIntrinsicResult(value: try jdkCall(
            owner, method, [], program.type(result),
            receiver: convert(requireValue(receiver), to: .reference(owner, nullable: false)),
            interface: true, resolved: program.expressionType(id)
        ))
    }

    func reflectionMember(_ receiverID: ExprID, name: String, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        let resolved = try? program.expressionType(receiverID)
        guard let sourceType = resolved ?? (program.sema.bindings.classRefTargetType(for: receiverID) == nil ? nil : .reference("kotlin/reflect/KClass", nullable: false)) else { return nil }
        let ownerName = sourceType.referenceName ?? ""
        let isClass = ownerName == "kotlin/reflect/KClass"
        let isCallable = ownerName.hasPrefix("kotlin/reflect/K") || program.sema.bindings.callableRefKind(for: receiverID) != nil || ownerName.hasPrefix("kotlin/jvm/functions/Function")
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        if name == "findAnnotations", args.isEmpty, isCallable {
            guard let semantic = program.sema.bindings.exprType(for: id), case let .classType(list) = program.sema.types.kind(of: semantic), let argument = list.args.first else { throw fail("Missing JVM repeatable annotation type.", id) }
            let annotationType: TypeID
            switch argument { case let .invariant(t), let .out(t), let .in(t): annotationType = t; case .star: throw fail("JVM findAnnotations needs a concrete annotation type.", id) }
            let klass = try javaClass(program.type(annotationType))
            let kotlinClass = try jdkCall("kotlin/jvm/internal/Reflection", "getOrCreateKotlinClass", [klass.type], .reference("kotlin/reflect/KClass", nullable: false), arguments: [klass])!
            return JVMIntrinsicResult(value: try jdkCall("kotlin/reflect/full/KAnnotatedElements", "findAnnotations", [.reference("kotlin/reflect/KAnnotatedElement", nullable: false), kotlinClass.type], .reference("java/util/List", nullable: false), arguments: [requireValue(receiverID), kotlinClass], resolved: program.expressionType(id)))
        }
        if ownerName == "java/lang/Class", name == "getAnnotationsByType", args.count == 1 {
            return JVMIntrinsicResult(value: try jdkCall(ownerName, name, [.reference("java/lang/Class", nullable: false)], .reference("[Ljava/lang/annotation/Annotation;", nullable: false), receiver: requireValue(receiverID), arguments: [requireValue(args[0].expr)], resolved: program.expressionType(id)))
        }
        if name == "findAnnotation", args.isEmpty, let target = try? program.expressionType(id), let targetName = target.referenceName, isCallable {
            let receiver = try convert(requireValue(receiverID), to: .reference("kotlin/reflect/KAnnotatedElement", nullable: false))
            let annotations = try jdkCall("kotlin/reflect/KAnnotatedElement", "getAnnotations", [], .reference("java/util/List", nullable: false), receiver: receiver, interface: true)!
            let iterator = try jdkCall("java/util/List", "iterator", [], .reference("java/util/Iterator", nullable: false), receiver: annotations, interface: true)!
            let result = try constant(.null, target), loop = label(), end = label(), next = label()
            mark(loop)
            let more = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
            instructions.append(.jumpIfFalse(more, end))
            let annotation = try jdkCall("java/util/Iterator", "next", [], object, receiver: iterator, interface: true)!
            let check = try value(.boolean)
            instructions += [.instanceOf(annotation, targetName, check), .jumpIfFalse(check, next)]
            let matched = try convert(annotation, to: target)
            instructions.append(.copy(matched, result))
            jump(end); mark(next); jump(loop); mark(end)
            return JVMIntrinsicResult(value: result)
        }
        if ownerName == "java/lang/Class", args.count == 1 {
            if name == "isAssignableFrom" {
                return JVMIntrinsicResult(value: try jdkCall(ownerName, name, [sourceType], .boolean,
                    receiver: requireValue(receiverID), arguments: [requireValue(args[0].expr)]))
            }
            if name == "getDeclaredField" {
                let field = JVMValueType.reference("java/lang/reflect/Field", nullable: false)
                return JVMIntrinsicResult(value: try jdkCall(ownerName, name, [.string], field,
                    receiver: requireValue(receiverID), arguments: [requireValue(args[0].expr)]))
            }
        }
        if ownerName == "java/lang/Class", name == "getAnnotation", args.count == 1 {
            return JVMIntrinsicResult(value: try jdkCall(ownerName, name, [.reference("java/lang/Class", nullable: false)], .reference("java/lang/annotation/Annotation", nullable: true), receiver: requireValue(receiverID), arguments: [requireValue(args[0].expr)], resolved: program.expressionType(id)))
        }
        if isClass, name == "java", args.isEmpty {
            if case let .callableRef(receiver, member, _) = arena.expr(receiverID),
               context.interner.resolve(member) == "class" {
                return JVMIntrinsicResult(value: try javaClassForClassReference(receiverID, receiver: receiver))
            }
            return JVMIntrinsicResult(value: try jdkCall("kotlin/jvm/JvmClassMappingKt", "getJavaClass", [sourceType], .reference("java/lang/Class", nullable: false), arguments: [requireValue(receiverID)]))
        }
        if name == "javaClass", args.isEmpty {
            return JVMIntrinsicResult(value: try runtimeClass(of: requireValue(receiverID)))
        }
        if ownerName == "java/lang/Class", name == "kotlin", args.isEmpty { return JVMIntrinsicResult(value: try jdkCall("kotlin/jvm/JvmClassMappingKt", "getKotlinClass", [sourceType], .reference("kotlin/reflect/KClass", nullable: false), arguments: [requireValue(receiverID)])) }
        if isClass, let method = program.sema.bindings.callBinding(for: id)
            .flatMap({ reflectionHierarchyMethodName(for: $0.chosenCallee) }), args.count == 1 {
            let kClass = JVMValueType.reference("kotlin/reflect/KClass", nullable: false)
            return JVMIntrinsicResult(value: try jdkCall(
                "kotlin/reflect/full/KClasses", method, [kClass, kClass], .boolean,
                arguments: [requireValue(receiverID), requireValue(args[0].expr)],
                resolved: program.expressionType(id)
            )!)
        }
        if isClass && ["memberProperties", "memberFunctions", "createInstance"].contains(name) {
            let result: JVMValueType = name == "createInstance" ? object : .reference("java/util/Collection", nullable: false)
            return JVMIntrinsicResult(value: try jdkCall("kotlin/reflect/full/KClasses", name == "createInstance" ? name : "get" + name.prefix(1).uppercased() + name.dropFirst(), [sourceType], result, arguments: [requireValue(receiverID)], resolved: program.expressionType(id)))
        }
        guard isCallable || ownerName == "java/lang/Class" else { return nil }
        // Keep the receiver unevaluated until a branch below owns the member
        // shape; function values can belong to later intrinsic families.
        if name == "call", isCallable {
            let bindings = program.sema.bindings
            let callBinding = bindings.callBinding(for: id)
            guard let selected = callBinding?.chosenCallee ?? bindings.identifierSymbol(for: id),
                  program.sema.symbols.symbol(selected)?.fqName
                    == ["kotlin", "reflect", "KCallable", "call"].map(context.interner.intern),
                  let signature = program.sema.symbols.functionSignature(for: selected)
            else { return nil }
            let receiver = try requireValue(receiverID)
            let spreadFlags = callBinding?.spreadFlags(for: args, signature: signature) ?? args.map(\.isSpread)
            let array = try reflectionCallArgumentArray(args, spreadFlags: spreadFlags)
            let logical = try program.expressionType(id)
            let resultType: JVMValueType = logical == .unit ? .reference("kotlin/Unit", nullable: false) : logical
            return JVMIntrinsicResult(value: try jdkCall("kotlin/reflect/KCallable", "call", [array.type], object, receiver: convert(receiver, to: .reference("kotlin/reflect/KCallable", nullable: false)), arguments: [array], interface: true, resolved: resultType))
        }
        if name == "callBy", isCallable {
            guard args.count == 1, !args[0].isSpread else { throw fail("JVM reflection callBy requires one argument map.", id) }
            let mapType: JVMValueType = .reference("java/util/Map", nullable: false)
            let receiver = try requireValue(receiverID)
            let arguments = try convert(requireValue(args[0].expr), to: mapType)
            let logical = try program.expressionType(id)
            let resultType: JVMValueType = logical == .unit ? .reference("kotlin/Unit", nullable: false) : logical
            return JVMIntrinsicResult(value: try jdkCall("kotlin/reflect/KCallable", "callBy", [mapType], object, receiver: convert(receiver, to: .reference("kotlin/reflect/KCallable", nullable: false)), arguments: [arguments], interface: true, resolved: resultType))
        }
        let propertyOwner = ownerName.hasPrefix("kotlin/reflect/KMutableProperty") ? ownerName : (ownerName.hasPrefix("kotlin/reflect/KProperty") ? ownerName : nil)
        if propertyOwner != nil, name == "getDelegate", !args.isEmpty, arena.isExplicitCall(id) {
            let sema = program.sema
            let binding = sema.bindings.callBinding(for: id)
            guard let selected = binding?.chosenCallee ?? sema.bindings.identifierSymbol(for: id),
                  let method = sema.symbols.symbol(selected), method.kind == .function,
                  method.name == context.interner.intern(name),
                  let owner = try catalogReflectionInterface(of: method)?.name,
                  let signature = sema.symbols.functionSignature(for: selected),
                  signature.parameterTypes.count == args.count, signature.returnType == sema.types.nullableAnyType
            else { return nil }
            let parameters = try signature.parameterTypes.map(program.erasedType)
            let receiver = try convert(requireValue(receiverID), to: .reference(owner, nullable: false))
            let values = try arguments(args, binding: binding, parameters: parameters, declarations: nil, id: id)
            return JVMIntrinsicResult(value: try jdkCall(
                owner, name, parameters, object, receiver: receiver, arguments: values.values,
                interface: true, resolved: program.expressionType(id)
            ))
        }
        if let propertyOwner, name == "getDelegate", args.isEmpty, arena.isExplicitCall(id),
           ["kotlin/reflect/KProperty0", "kotlin/reflect/KMutableProperty0"].contains(propertyOwner) {
            let type = JVMValueType.reference("kotlin/reflect/KProperty0", nullable: false)
            let receiver = try requireValue(receiverID)
            return JVMIntrinsicResult(value: try jdkCall("kotlin/reflect/KProperty0", name, [], object, receiver: convert(receiver, to: type), interface: true, resolved: program.expressionType(id)))
        }
        if let propertyOwner, name == "invoke", args.isEmpty, arena.isExplicitCall(id),
           ["kotlin/reflect/KProperty0", "kotlin/reflect/KMutableProperty0", "kotlin/reflect/KProperty0$Getter"].contains(propertyOwner) {
            let type = JVMValueType.reference("kotlin/jvm/functions/Function0", nullable: false)
            let receiver = try requireValue(receiverID)
            return JVMIntrinsicResult(value: try jdkCall("kotlin/jvm/functions/Function0", name, [], object, receiver: convert(receiver, to: type), interface: true, resolved: program.expressionType(id)))
        }
        if propertyOwner == "kotlin/reflect/KMutableProperty0$Setter", name == "invoke", args.count == 1, arena.isExplicitCall(id) {
            let type = JVMValueType.reference("kotlin/jvm/functions/Function1", nullable: false)
            let result = JVMValueType.reference("kotlin/Unit", nullable: false)
            let receiver = try requireValue(receiverID)
            return JVMIntrinsicResult(value: try jdkCall("kotlin/jvm/functions/Function1", name, [object], object, receiver: convert(receiver, to: type), arguments: [requireValue(args[0].expr)], interface: true, resolved: result))
        }
        if let propertyOwner, ["get", "set"].contains(name), arena.isExplicitCall(id) {
            let receiver = try requireValue(receiverID)
            let types = Array(repeating: object, count: args.count)
            let values = try args.map { try requireValue($0.expr) }
            return JVMIntrinsicResult(value: try jdkCall(propertyOwner, name, types, name == "set" ? .unit : object, receiver: receiver, arguments: values, interface: true, resolved: name == "set" ? .unit : program.expressionType(id)))
        }
        if name == "isInstance", args.count == 1, isClass || ownerName == "java/lang/Class" {
            let receiver = try requireValue(receiverID)
            return JVMIntrinsicResult(value: try jdkCall(ownerName, name, [object], .boolean, receiver: receiver, arguments: [requireValue(args[0].expr)], interface: isClass))
        }
        if !arena.isExplicitCall(id), args.isEmpty {
            if ownerName == "java/lang/Class", name == "enumConstants" {
                let receiver = try requireValue(receiverID)
                let result: JVMValueType = .reference("[Ljava/lang/Object;", nullable: true)
                return JVMIntrinsicResult(value: try jdkCall(ownerName, "getEnumConstants", [], result,
                    receiver: receiver, resolved: program.expressionType(id)))
            }
            let accessorOwner: String? = switch (name, propertyOwner ?? "") {
            case ("getter", "kotlin/reflect/KProperty0"), ("getter", "kotlin/reflect/KMutableProperty0"):
                "kotlin/reflect/KProperty0"
            case ("getter", "kotlin/reflect/KProperty"), ("getter", "kotlin/reflect/KMutableProperty"),
                 ("getter", "kotlin/reflect/KProperty1"), ("getter", "kotlin/reflect/KMutableProperty1"):
                "kotlin/reflect/KProperty"
            case ("setter", "kotlin/reflect/KMutableProperty0"):
                "kotlin/reflect/KMutableProperty0"
            case ("setter", "kotlin/reflect/KMutableProperty"), ("setter", "kotlin/reflect/KMutableProperty1"):
                "kotlin/reflect/KMutableProperty"
            default:
                nil
            }
            if let accessorOwner {
                let kind = name == "getter" ? "Getter" : "Setter"
                let type = JVMValueType.reference(accessorOwner, nullable: false)
                let accessor = JVMValueType.reference(accessorOwner + "$" + kind, nullable: false)
                let receiver = try requireValue(receiverID)
                return JVMIntrinsicResult(value: try jdkCall(accessorOwner, "get" + kind, [], accessor,
                    receiver: convert(receiver, to: type), interface: true, resolved: program.expressionType(id)))
            }
            if isCallable, let accessor = try catalogPropertyAccessor(id, receiver: receiverID) {
                return accessor
            }
            let callableProperties = ["name", "parameters", "returnType", "isInline", "isOperator", "isSuspend", "isLateinit", "isConst"]
            let classProperties = ["simpleName", "qualifiedName", "members", "constructors", "nestedClasses", "objectInstance", "isFinal", "isOpen", "isAbstract", "isSealed", "isData", "isInner", "isCompanion", "isFun", "isValue"]
            var declaring: String?
            var result = try program.expressionType(id)
            if name == "annotations" { declaring = "kotlin/reflect/KAnnotatedElement"; result = .reference("java/util/List", nullable: false) }
            else if isClass, classProperties.contains(name) { declaring = ownerName }
            else if ownerName == "java/lang/Class", ["name", "simpleName", "isAnnotation"].contains(name) { declaring = ownerName }
            else if ["kotlin/reflect/KParameter", "kotlin/reflect/KType"].contains(ownerName) { declaring = ownerName }
            else if callableProperties.contains(name) {
                if name == "isSuspend" {
                    // KCallable owns the base contract; KFunction may override it.
                    // Use the selected property instead of casting every callable
                    // (including KProperty) to KFunction.
                    let sema = program.sema
                    guard let selected = sema.bindings.identifierSymbol(for: id) ?? sema.bindings.callBinding(for: id)?.chosenCallee else { return nil }
                    let property = sema.symbols.propertySymbol(forAccessor: selected)
                        ?? sema.symbols.accessorOwnerProperty(for: selected) ?? selected
                    guard let declaration = sema.symbols.symbol(property), declaration.kind == .property,
                          declaration.name == context.interner.intern(name),
                          let parent = sema.symbols.parentSymbol(for: property),
                          sema.symbols.symbol(parent)?.kind == .interface else { return nil }
                    let owner = try program.className(parent)
                    guard owner == "kotlin/reflect/KCallable" || owner == "kotlin/reflect/KFunction" else { return nil }
                    declaring = owner
                } else {
                    declaring = ["isInline", "isOperator"].contains(name) ? "kotlin/reflect/KFunction" : (["isLateinit", "isConst"].contains(name) ? "kotlin/reflect/KProperty" : "kotlin/reflect/KCallable")
                }
            }
            if let declaring {
                let receiver = try requireValue(receiverID)
                if name == "objectInstance" { result = object }
                if name == "classifier" { result = .reference("kotlin/reflect/KClassifier", nullable: true) }
                let methodName = name.hasPrefix("is") ? name : "get" + name.prefix(1).uppercased() + name.dropFirst()
                return JVMIntrinsicResult(value: try jdkCall(declaring, methodName, [], result, receiver: convert(receiver, to: .reference(declaring, nullable: false)), interface: declaring != "java/lang/Class", resolved: program.expressionType(id)))
            }
        }
        return nil
    }
}
