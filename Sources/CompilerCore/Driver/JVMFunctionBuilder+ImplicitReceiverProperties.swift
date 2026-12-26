import Foundation

extension JVMFunctionBuilder {
    func implicitReceiverProperty(_ id: ExprID, name: InternedString) throws -> JVMValue? {
        let sema = program.sema
        let bindings = sema.bindings
        let property = context.interner.resolve(name)
        switch property {
        case "javaClass", "length", "code", "size":
            break
        default:
            return nil
        }
        let memberNameMatches = bindings.implicitReceiverMemberNames[id] == name
        guard property == "javaClass" || memberNameMatches else { return nil }

        let localShadow = scopes.contains(where: { $0[name] != nil })
        let selectedSymbol = property == "javaClass"
            ? bindings.identifierSymbol(for: id) ?? bindings.callBinding(for: id)?.chosenCallee
            : nil
        let specialProperty = selectedSymbol
            .flatMap { sema.symbols.accessorOwnerProperty(for: $0) ?? $0 }
            .flatMap { sema.symbols.symbol($0) }
        let isSpecialJavaClass = property == "javaClass"
            && specialProperty?.fqName.map(context.interner.resolve) == ["kotlin", "jvm", "javaClass"]
        guard isSpecialJavaClass || memberNameMatches else { return nil }
        let specialReceiver = isSpecialJavaClass && !localShadow ? implicitExtensionReceiver(id) : nil
        let selected = bindings.implicitReceiverOuterReceiver(for: id)
        let contextualReceiver = selected.flatMap { contextualReceivers[$0] }

        let receiverDecision = LeanJVMImplicitReceiverProperty.receiver(
            localShadow: localShadow,
            specialJavaClass: isSpecialJavaClass,
            specialReceiverAvailable: specialReceiver != nil,
            memberNameMatches: memberNameMatches,
            contextualReceiverAvailable: contextualReceiver != nil,
            extensionReceiverAvailable: extensionValue != nil,
            thisReceiverAvailable: thisValue != nil
        )
        let receiver: JVMValue
        switch receiverDecision {
        case .none:
            return nil
        case .runtimeClass:
            guard let specialReceiver else { throw fail("Missing implicit JVM javaClass receiver.", id) }
            if inlineStack.isEmpty, specialReceiver.slot == extensionValue?.slot,
               let primitive = jvmPrimitiveJavaClassType(semanticSignature?.receiverType, types: sema.types) {
                return try javaClass(primitive)
            }
            return try runtimeClass(of: specialReceiver)
        case .contextual:
            guard let contextualReceiver else { throw fail("Missing implicit JVM member property receiver.", id) }
            receiver = contextualReceiver
        case .extensionReceiver:
            guard let extensionValue else { throw fail("Missing implicit JVM member property receiver.", id) }
            receiver = extensionValue
        case .instance:
            guard let thisValue else { throw fail("Missing implicit JVM member property receiver.", id) }
            receiver = thisValue
        case .missingReceiver:
            throw fail("Missing implicit JVM member property receiver.", id)
        }

        let declaration = selectedSymbol.flatMap { sema.symbols.symbol($0) }
        let javaClassDeclaration: LeanJVMImplicitReceiverProperty.JavaClassDeclaration
        if declaration?.fqName.map(context.interner.resolve) == ["kotlin", "jvm", "javaClass"] {
            javaClassDeclaration = .canonical
        } else if declaration == nil {
            javaClassDeclaration = .unknown
        } else {
            javaClassDeclaration = .other
        }

        let isArray = receiver.type.referenceName?.hasPrefix("[") == true
        var isMap = false
        var isCollection = false
        if property == "size", !isArray {
            let receiverType = selected.flatMap { sema.symbols.propertyType(for: $0) }
                ?? semanticSignature?.receiverType
                ?? bindings.implicitExtensionReceiver(for: id).flatMap { sema.symbols.propertyType(for: $0) }
            let mapSymbol = sema.symbols.lookup(fqName: ["kotlin", "collections", "Map"].map(context.interner.intern))
            let collectionSymbol = sema.symbols.lookup(fqName: ["kotlin", "collections", "Collection"].map(context.interner.intern))
            isMap = receiver.type.referenceName == "java/util/Map" || (receiverType.flatMap { type in
                mapSymbol.map { target in
                    sema.types.isSubtype(type, sema.types.make(.classType(ClassType(classSymbol: target))))
                }
            } ?? false)
            isCollection = receiver.type.referenceName.map {
                JVMClasspathIndex.collectionNames.values.contains($0) && $0 != "java/util/Map"
            } == true || (receiverType.flatMap { type in
                collectionSymbol.map { target in
                    sema.types.isSubtype(type, sema.types.make(.classType(ClassType(classSymbol: target))))
                }
            } ?? false)
        }

        let action = LeanJVMImplicitReceiverProperty.action(
            property: property,
            javaClassDeclaration: javaClassDeclaration,
            receiverIsText: receiver.type.isText,
            receiverIsChar: receiver.type == .char,
            receiverIsArray: isArray,
            receiverIsMap: isMap,
            receiverIsCollection: isCollection
        )
        switch action {
        case .none:
            return nil
        case .runtimeJavaClass:
            return try runtimeJavaClass(receiver)
        case .textLength, .arraySize:
            return try textLength(receiver)
        case .characterCode:
            return try convert(receiver, to: .int)
        case .mapSize:
            return try jdkCall(
                "java/util/Map", "size", [], .int,
                receiver: receiver,
                interface: true,
                resolved: program.expressionType(id)
            )
        case .collectionSize:
            return try jdkCall(
                "java/util/Collection", "size", [], .int,
                receiver: receiver,
                interface: true,
                resolved: program.expressionType(id)
            )
        }
    }

    func implicitCollectionIteratorCall(_ symbol: SymbolID, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard args.isEmpty,
              let method = program.collectionInterfaceMethods[symbol],
              method.name == "iterator",
              let receiver = implicitExtensionReceiver(id) else { return nil }
        return JVMIntrinsicResult(value: try jdkCall(
            method.owner,
            method.name,
            method.parameters,
            method.result,
            receiver: receiver,
            interface: method.isInterface,
            resolved: program.expressionType(id)
        ))
    }
}
