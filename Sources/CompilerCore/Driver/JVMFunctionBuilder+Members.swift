import Foundation

extension JVMFunctionBuilder {
    func instance(_ id: ExprID) throws -> JVMValue {
        let property: JVMProperty?
        if case .compoundAssign = arena.expr(id) {
            property = nil
        } else {
            property = propertyBinding(id)
        }
        return try instance(id, property: property, memberOwner: memberDispatchOwner(id))
    }
    func instance(_ id: ExprID, property: JVMProperty) throws -> JVMValue {
        try instance(id, property: property, memberOwner: property.getter.owner)
    }
    func instance(_ id: ExprID, property: JVMProperty?, memberOwner: String?) throws -> JVMValue {
        let receiver = try unconvertedInstance(id, property: property, memberOwner: memberOwner)
        if property?.getter.isStatic == true { return receiver }
        let objectName = memberOwner
        guard let objectName, !isMemberReceiver(receiver, owner: objectName) else { return receiver }
        // A smart-cast implicit receiver retains its original physical local
        // type. Narrow it to the selected member's owner before invocation.
        return try convert(receiver, to: .reference(objectName, nullable: false))
    }
    func unconvertedInstance(_ id: ExprID, property: JVMProperty?, memberOwner: String?) throws -> JVMValue {
        if let property, property.getter.isStatic {
            guard let receiverType = property.getter.parameters.first else {
                return try constant(.null, .reference("java/lang/Object", nullable: true))
            }
            guard let receiver = implicitExtensionReceiver(id) else { throw fail("Missing JVM extension property receiver.", id) }
            return try convert(receiver, to: receiverType)
        }
        let bindings = program.sema.bindings
        func availableContextualReceiver(_ symbol: SymbolID) -> JVMValue? {
            guard let receiver = contextualReceivers[symbol],
                  !beforeDelegation || receiver.slot != thisValue?.slot else { return nil }
            return receiver
        }
        if let property {
            let propertyOwner = property.getter.owner
            func outerPropertyReceiver() -> JVMValue? {
                guard let symbol = bindings.implicitReceiverOuterReceiver(for: id),
                      let receiver = contextualReceivers[symbol], isMemberReceiver(receiver, owner: propertyOwner),
                      !beforeDelegation || receiver.slot != thisValue?.slot else { return nil }
                return receiver
            }
            let compoundAssignment: Bool
            if case .compoundAssign = arena.expr(id) {
                compoundAssignment = true
            } else {
                compoundAssignment = false
            }
            if !compoundAssignment, let receiver = outerPropertyReceiver() { return receiver }
            if let extensionValue, isMemberReceiver(extensionValue, owner: propertyOwner) { return extensionValue }
            if let thisValue, !beforeDelegation, isMemberReceiver(thisValue, owner: propertyOwner) { return thisValue }
            if compoundAssignment, let receiver = outerPropertyReceiver() { return receiver }
            if let lexical = program.classes.values.first(where: { $0.name == propertyOwner }),
               let receiver = availableContextualReceiver(lexical.symbol) { return receiver }
        }
        // An object-member import binds its singleton independently of the
        // active extension receiver, even when their nominal types match.
        if property == nil, let symbol = bindings.callBinding(for: id)?.dispatchReceiverSymbol,
           let object = program.classes[symbol], object.isObject {
            // During singleton initialization its contextual this is already
            // available before the static singleton field is assigned.
            if let receiver = availableContextualReceiver(symbol) { return receiver }
            return try singleton(object)
        }
        if property == nil {
            let dispatchReceiver: SymbolID?
            if case .compoundAssign = arena.expr(id) {
                dispatchReceiver = bindings.callBinding(for: id)?.dispatchReceiverSymbol
            } else {
                dispatchReceiver = bindings.implicitReceiverOuterReceiver(for: id) ?? bindings.callBinding(for: id)?.dispatchReceiverSymbol
            }
            if let symbol = dispatchReceiver, let receiver = availableContextualReceiver(symbol) { return receiver }
        }
        let objectName = memberOwner
        // For an unqualified ordinary member, the extension receiver precedes
        // the dispatch owner even when both have the same nominal type.
        // This also selects the closest owner for a member-extension callee;
        // its explicit extension argument is supplied separately by sourceCall.
        if let extensionValue, let objectName,
           isMemberReceiver(extensionValue, owner: objectName) { return extensionValue }
        if let thisValue, let owner, !beforeDelegation, objectName == owner.name { return thisValue }
        if let name = objectName, let lexical = program.classes.values.first(where: { $0.name == name }), let receiver = availableContextualReceiver(lexical.symbol) { return receiver }
        if let name = objectName, let object = program.classes.values.first(where: { $0.name == name && $0.isObject }) { return try singleton(object) }
        if let name = objectName, let object = try importedSingleton(name) { return object }
        if let selected = bindings.identifierSymbol(for: id) ?? bindings.callBinding(for: id)?.chosenCallee {
            let symbols = program.sema.symbols
            let member = symbols.propertySymbol(forAccessor: selected) ?? selected
            if let companion = symbols.parentSymbol(for: member), let parent = symbols.parentSymbol(for: companion),
               symbols.companionObjectSymbol(for: parent) == companion,
               let receiver = try externalCompanionValue(for: parent) { return receiver }
        }
        guard !beforeDelegation else { throw fail("JVM member access requires an initialized this.", id) }
        if let value = extensionValue ?? thisValue { return value }
        throw fail("JVM member access requires a receiver.", id)
    }
    func memberDispatchOwner(_ id: ExprID) -> String? {
        if let symbol = program.sema.bindings.callBinding(for: id)?.chosenCallee,
           let method = program.methods[symbol] ?? context.jvmImports?.method(for: symbol) ?? program.textLibraryMethods[symbol]?.method {
            return method.owner
        }
        if case .compoundAssign = arena.expr(id) { return nil }
        return propertyBinding(id)?.getter.owner
    }
    func isMemberReceiver(_ value: JVMValue, owner: String) -> Bool {
        var pending = value.type.referenceName.map { [$0] } ?? []
        var visited: Set<String> = []
        while let name = pending.popLast() {
            if name == owner { return true }
            guard visited.insert(name).inserted else { continue }
            if let plan = program.classes.values.first(where: { $0.name == name }) {
                pending += [plan.superclass] + plan.interfaces
            } else if let imported = context.jvmImports?.classes[name] {
                pending += [imported.superclass].compactMap { $0 } + imported.interfaces
            }
        }
        return false
    }
    func isSuper(_ id: ExprID) -> Bool {
        if case .superRef = arena.expr(id) { return true }
        return false
    }
    func mappedBuiltinMemberOwner(_ id: ExprID) throws -> String? {
        let sema = program.sema
        guard let selected = sema.bindings.callBinding(for: id)?.chosenCallee ?? sema.bindings.identifierSymbol(for: id) else { return nil }
        let declaration = sema.symbols.propertySymbol(forAccessor: selected) ?? selected
        guard let parent = sema.symbols.parentSymbol(for: declaration) else { return nil }
        return JVMClasspathIndex.builtinName(try program.className(parent))
    }

    /// Resolves the imported classfile that hosts a property's accessors.
    /// Companion/object members have no classfile of their own, so walk up to
    /// the enclosing nominal when the direct parent is not imported.
    func importedPropertyOwner(parent: SymbolID) -> (name: String, info: JVMClassInfo)? {
        var candidate = parent
        for _ in 0..<3 {
            if let name = try? program.className(candidate),
               let info = context.jvmImports?.classes[name] {
                return (name, info)
            }
            guard let next = program.sema.symbols.parentSymbol(for: candidate) else { return nil }
            candidate = next
        }
        return nil
    }

    func javaImportedTypeInherits(_ name: String, _ target: String) -> Bool {
        context.jvmImports?.inheritsJavaType(name, target) ?? false
    }

    func propertyBinding(_ id: ExprID) -> JVMProperty? {
        let sema = program.sema
        func sourceProperty(for candidate: SymbolID) -> JVMProperty? {
            if let property = program.properties[candidate] { return property }
            let owner = sema.symbols.propertySymbol(forAccessor: candidate)
                ?? sema.symbols.accessorOwnerProperty(for: candidate)
                ?? sema.symbols.parentSymbol(for: candidate).flatMap { parent in
                    sema.symbols.symbol(parent)?.kind == .property ? parent : nil
                }
            return owner.flatMap { program.properties[$0] }
        }
        if let symbol = sema.bindings.identifierSymbol(for: id), let property = sourceProperty(for: symbol) { return property }
        if let call = sema.bindings.callBinding(for: id) {
            if let property = sourceProperty(for: call.chosenCallee) { return property }
        }
        let selected = sema.bindings.identifierSymbol(for: id) ?? sema.bindings.callBinding(for: id)?.chosenCallee
        if let property = resolvedPropertyBinding(for: selected) { return property }
        if let selected {
            let symbol = sema.symbols.propertySymbol(forAccessor: selected)
                ?? sema.symbols.accessorOwnerProperty(for: selected)
                ?? selected
            // The ordinary source/imported routes above remain authoritative.
            // Only explicit member writes may use a mapped catalog accessor pair.
            switch arena.expr(id) {
            case .memberAssign, .safeMemberAssign:
                if let property = program.catalogMappedMutableProperty(for: symbol) { return property }
            default:
                break
            }
        }
        let name: InternedString?
        switch arena.expr(id) {
        case let .nameRef(n, _), let .localAssign(n, _, _), let .compoundAssign(_, n, _, _): name = n
        default: name = nil
        }
        if let name { return owner?.properties.first { $0.2.name == context.interner.resolve(name) }?.2 }
        return nil
    }
    /// Ordinary resolved-symbol property binding, without expression-name or
    /// mapped write fallbacks. A callable-property expression binds its invoke
    /// separately from the declaration whose value must first be read.
    func resolvedPropertyBinding(for selected: SymbolID?) -> JVMProperty? {
        let sema = program.sema
        func isThrowableLocalizedMessage(_ semanticSymbol: SemanticSymbol, symbol: SymbolID) -> Bool {
            let fqName = semanticSymbol.fqName.map { context.interner.resolve($0) }
            if fqName == ["kotlin", "Throwable", "localizedMessage"] { return true }
            guard fqName == ["kotlin", "localizedMessage"],
                  let receiverType = sema.symbols.extensionPropertyReceiverType(for: symbol),
                  case let .classType(receiverClass) = sema.types.kind(of: receiverType) else { return false }
            return sema.symbols.symbol(receiverClass.classSymbol)?.fqName == program.knownNames.kotlinThrowableFQName
        }
        if let selected {
            let symbol = sema.symbols.propertySymbol(forAccessor: selected)
                ?? sema.symbols.accessorOwnerProperty(for: selected)
                ?? selected
            if let semanticSymbol = sema.symbols.symbol(symbol), semanticSymbol.kind == .property,
               semanticSymbol.fqName == program.knownNames.kotlinCoroutinesIntrinsicsCoroutineSuspendedFQName {
                let type: JVMValueType = .reference("java/lang/Object", nullable: true)
                let getter = JVMForeignMethod(owner: "kotlin/coroutines/intrinsics/IntrinsicsKt", name: "getCOROUTINE_SUSPENDED", descriptor: "()Ljava/lang/Object;", parameters: [], result: type, isStatic: true, isInterface: false, isAbstract: false)
                return JVMProperty(name: "COROUTINE_SUSPENDED", type: type, getter: getter, setter: nil, field: nil, modifiers: [.public])
            }
            if let semanticSymbol = sema.symbols.symbol(symbol), semanticSymbol.kind == .property,
               isThrowableLocalizedMessage(semanticSymbol, symbol: symbol),
               let propertyType = sema.symbols.propertyType(for: symbol),
               let type = try? program.type(propertyType) {
                let getter = JVMForeignMethod(
                    owner: "java/lang/Throwable", name: "getLocalizedMessage",
                    descriptor: "()Ljava/lang/String;", parameters: [], result: type,
                    isStatic: false, isInterface: false, isAbstract: false
                )
                return JVMProperty(name: "localizedMessage", type: type, getter: getter, setter: nil, field: nil, modifiers: [.public])
            }
            if let semanticSymbol = sema.symbols.symbol(symbol), semanticSymbol.kind == .property,
               let parent = sema.symbols.parentSymbol(for: symbol),
               let resolvedOwner = importedPropertyOwner(parent: parent),
               let propertyType = sema.symbols.propertyType(for: symbol),
               let type = try? program.type(propertyType) {
                let owner = resolvedOwner.name
                let info = resolvedOwner.info
                let name = context.interner.resolve(semanticSymbol.name)
                let capital = String(name.prefix(1)).uppercased() + name.dropFirst()
                if sema.symbols.symbol(parent)?.kind == .object {
                    let containing = sema.symbols.parentSymbol(for: parent).flatMap { try? program.className($0) }
                        .flatMap { context.jvmImports?.classes[$0] }
                    for fieldOwner in [info, containing].compactMap({ $0 }) {
                        guard let field = fieldOwner.fields.first(where: {
                            $0.name == name && $0.isStatic && $0.isPublic && $0.descriptor == type.descriptor
                                && ($0.constantValue == nil || program.textLibraryFields[symbol]?.owner == fieldOwner.name)
                        }) else { continue }
                        let getter = JVMForeignMethod(owner: fieldOwner.name, name: name, descriptor: "()" + type.descriptor,
                            parameters: [], result: type, isStatic: true, isInterface: fieldOwner.isInterface, isAbstract: false)
                        var property = JVMProperty(name: name, type: type, getter: getter, setter: nil,
                            field: JVMField(owner: fieldOwner.name, name: name, type: type, access: field.access), modifiers: [.public])
                        property.isDirectField = true
                        return property
                    }
                }
                // The owned stdlib exposes additional unboxed primitive-range
                // getters in Kotlin metadata. Prefer the portable public
                // getter when the loaded class actually exports it as well.
                if let portable = JVMRangeGetterABI.portableResult(owner: owner, property: name),
                   let getter = info.methods.first(where: {
                       $0.name == "get" + capital && !$0.isStatic && !$0.isProtected && !$0.isPackagePrivate
                           && $0.parameters.isEmpty && $0.result.descriptor == portable.descriptor
                   }) {
                    return JVMProperty(name: name, type: type, getter: getter, setter: nil,
                                       field: nil, modifiers: [.public])
                }
                if let property = info.kotlinMemberProperties[name] {
                    if property.getter.isAccessorlessField,
                       let importedField = info.fields.first(where: { $0.name == name && $0.descriptor == type.descriptor }),
                       let fieldType = try? JVMDescriptor.parse("()" + importedField.descriptor).1 {
                        let field = JVMField(owner: owner, name: name, type: fieldType, access: importedField.access)
                        var bound = JVMProperty(name: name, type: type, getter: property.getter,
                                                setter: property.setter, field: field, modifiers: [.public])
                        bound.accessesForeignField = true
                        return bound
                    }
                    return JVMProperty(name: name, type: type, getter: property.getter,
                                       setter: property.setter, field: nil, modifiers: [.public])
                }
                // `const val` members (e.g. `LinearLayout.VERTICAL`) have no
                // accessor method; bind them to their compile-time literal.
                if let declaration = program.declarationIDsBySymbol[symbol]?.first,
                   case let .propertyDecl(property) = arena.decl(declaration),
                   property.modifiers.contains(.const), let initial = property.initializer,
                   let annotationValue = try? program.annotationConstant(initial),
                   case let .constant(constant) = annotationValue {
                    var field = JVMField(owner: info.name, name: name, type: type, access: 0x19)
                    field.constantValue = constant
                    let getter = JVMForeignMethod(
                        owner: info.name, name: "get" + capital,
                        descriptor: "()\(type.descriptor)", parameters: [], result: type,
                        isStatic: true, isInterface: info.isInterface, isAbstract: false
                    )
                    return JVMProperty(name: name, type: type, getter: getter, setter: nil, field: field, modifiers: [.public])
                }
                if let importedField = info.fields.first(where: {
                    $0.name == name && ($0.descriptor == type.descriptor
                        || $0.isFinal && $0.descriptor == type.boxedCarrier.descriptor)
                        && (info.isRuntimeInstanceField($0)
                            || sema.symbols.symbol(parent)?.kind == .object && info.isRuntimeStaticField($0))
                }), let fieldType = try? JVMDescriptor.parse("()" + importedField.descriptor).1 {
                    let field = JVMField(owner: owner, name: name, type: fieldType, access: importedField.access)
                    let getter = JVMForeignMethod(
                        owner: owner, name: "get" + capital,
                        descriptor: "()" + fieldType.descriptor, parameters: [], result: fieldType, isStatic: importedField.isStatic, isInterface: info.isInterface, isAbstract: false
                    )
                    var property = JVMProperty(name: name, type: type, getter: getter, setter: nil, field: field, modifiers: [.public])
                    property.accessesForeignField = true
                    return property
                }
                if let getter = info.kotlinStaticProperties[name]?.getter, getter.result.descriptor == type.descriptor,
                   sema.symbols.symbol(parent)?.kind == .object {
                    return JVMProperty(name: name, type: type, getter: getter, setter: nil, field: nil, modifiers: [.public])
                }
                let javaMapViewMethod: String? = {
                    guard context.jvmImports?.isJavaConcurrentMapClass(owner) == true else { return nil }
                    switch name {
                    case "keys": return "keySet"
                    case "values": return "values"
                    case "entries": return "entrySet"
                    default: return nil
                    }
                }()
                let names: [String]
                if info.flags & 0x2000 != 0
                    || javaMapViewMethod != nil
                    || (name == "size" && (owner.hasPrefix("java/util/") || context.jvmImports?.isJavaCollectionOrMapClass(owner) == true)) {
                    names = [javaMapViewMethod ?? name]
                } else {
                    names = name.hasPrefix("is") && name.count > 2 ? [name, "get" + capital] : ["get" + capital]
                }
                let acceptsGetterResult = { (method: JVMForeignMethod) -> Bool in
                    if method.result.descriptor == type.descriptor { return true }
                    guard javaMapViewMethod != nil, let target = type.referenceName,
                          let resultName = method.result.referenceName else { return false }
                    return self.javaImportedTypeInherits(resultName, target)
                }
                // Companion members compile to static methods on the outer
                // classfile; instance members stay virtual.
                func getterCandidate(_ method: JVMForeignMethod) -> Bool {
                    (names.contains(method.name) || info.isKotlinFileFacade == nil
                        && JVMClasspathIndex.javaGetterPropertyName(method.name) == name)
                        && !method.isConstructor && method.parameters.isEmpty
                }
                let imported = info.methods.first {
                    getterCandidate($0) && !$0.isStatic && acceptsGetterResult($0)
                } ?? info.methods.first {
                    getterCandidate($0) && !$0.isStatic && info.isKotlinFileFacade == nil
                        && $0.result.descriptor == type.boxedCarrier.descriptor
                } ?? info.methods.first {
                    names.contains($0.name) && $0.isStatic && $0.parameters.isEmpty && acceptsGetterResult($0)
                }
                if let imported {
                    // `var` properties need their Java setter for writes;
                    // resolve `setX` on the owner or its superclass chain,
                    // falling back to a synthetic signature when the classfile
                    // has none (contract-only vars).
                    var setter: JVMForeignMethod?
                    let isVar = semanticSymbol.flags.contains(.mutable)
                    if isVar {
                        let capital = String(name.prefix(1)).uppercased() + name.dropFirst()
                        let booleanIs = name.hasPrefix("is") && name.count > 2 && name.dropFirst(2).first!.isUppercase
                        let setterName = if imported.name.hasPrefix("get") {
                            "set" + imported.name.dropFirst(3)
                        } else if booleanIs {
                            "set" + name.dropFirst(2)
                        } else {
                            "set" + capital
                        }
                        var visited: Set<String> = []
                        var nextName: String? = owner
                        var found: JVMForeignMethod?
                        while let current = nextName, visited.insert(current).inserted,
                              let cinfo = context.jvmImports?.classes[current] {
                            found = cinfo.methods.first(where: {
                                $0.name == setterName && $0.isStatic == imported.isStatic && !$0.isConstructor
                                    && context.jvmImports?.kotlinFunction($0)?.isSuspend != true
                                    && $0.parameters.count == 1 && $0.parameters[0].descriptor == imported.result.descriptor
                            }) ?? cinfo.methods.first(where: {
                                $0.name == setterName && $0.isStatic == imported.isStatic && !$0.isConstructor
                                    && context.jvmImports?.kotlinFunction($0)?.isSuspend != true
                                    && $0.parameters.count == 1
                            })
                            if found != nil { break }
                            nextName = cinfo.superclass
                        }
                        if let method = found {
                            setter = method
                        } else {
                            setter = JVMForeignMethod(
                                owner: info.name, name: setterName,
                                descriptor: "(\(type.descriptor))V", parameters: [type], result: .unit,
                                isStatic: imported.isStatic, isInterface: info.isInterface, isAbstract: false
                            )
                        }
                    }
                    return JVMProperty(name: name, type: type, getter: imported, setter: setter, field: nil, modifiers: [.public])
                }
                if let field = info.fields.first(where: {
                    $0.name == name && $0.isPublic && $0.isStatic && $0.access & 0x1000 == 0
                }), let fieldType = try? JVMDescriptor.parse("()" + field.descriptor).1,
                   fieldType.descriptor == type.descriptor {
                    let jvmField = JVMField(owner: info.name, name: field.name, type: fieldType, access: field.access)
                    let getter = JVMForeignMethod(
                        owner: info.name, name: field.name,
                        descriptor: "()\(fieldType.descriptor)", parameters: [], result: fieldType,
                        isStatic: true, isInterface: info.isInterface, isAbstract: false
                    )
                    var setter: JVMForeignMethod?
                    if !field.isFinal {
                        setter = JVMForeignMethod(
                            owner: info.name, name: field.name,
                            descriptor: "(\(fieldType.descriptor))V", parameters: [fieldType], result: .unit,
                            isStatic: true, isInterface: info.isInterface, isAbstract: false
                        )
                    }
                    var property = JVMProperty(name: name, type: type, getter: getter, setter: setter, field: jvmField, modifiers: [.public])
                    property.isImportedField = true
                    return property
                }
            }
        }
        return nil
    }
    func superMethod(_ method: JVMForeignMethod, receiver: ExprID?) throws -> JVMForeignMethod {
        var selected = method
        selected.isSpecial = true
        guard method.isInterface, let owner else { return selected }
        func inherits(_ name: String, _ target: String, visited: Set<String>) -> Bool {
            if name == target { return true }
            guard !visited.contains(name) else { return false }
            let parents = program.classes.values.first(where: { $0.name == name })?.interfaces ?? context.jvmImports?.classes[name]?.interfaces ?? []
            return parents.contains { inherits($0, target, visited: visited.union([name])) }
        }
        var qualifier: String?
        if let receiver, case let .superRef(name, _, _) = arena.expr(receiver) { qualifier = name.map(context.interner.resolve) }
        func matchesQualifier(_ interface: String, _ qualifier: String) -> Bool {
            if interface.split(separator: "/").last.map(String.init) == qualifier || interface.replacingOccurrences(of: "/", with: ".") == qualifier { return true }
            let simple = qualifier.split(separator: ".").last.map(String.init) ?? qualifier
            return JVMClasspathIndex.collectionNames[simple] == interface && (qualifier == simple || qualifier == "kotlin.collections." + simple)
        }
        let receiverOwner = thisValue?.type.referenceName.flatMap { name in
            program.classes.values.first { $0.name == name }
        } ?? owner
        let candidates = receiverOwner.interfaces.filter { interface in
            (qualifier == nil || matchesQualifier(interface, qualifier!)) && inherits(interface, method.owner, visited: [])
        }
        guard let target = candidates.first else {
            if method.owner == "java/util/Map", ["getOrDefault", "putIfAbsent"].contains(method.name), owner.superclass != "java/lang/Object" {
                selected = JVMForeignMethod(owner: owner.superclass, name: method.name, descriptor: method.descriptor, parameters: method.parameters, result: method.result, isStatic: false, isInterface: false, isAbstract: method.isAbstract, isSpecial: true)
                selected.isSuspend = method.isSuspend
                return selected
            }
            throw fail("JVM interface super call requires a direct superinterface.", receiver)
        }
        selected = JVMForeignMethod(owner: target, name: method.name, descriptor: method.descriptor, parameters: method.parameters, result: method.result, isStatic: false, isInterface: true, isAbstract: method.isAbstract, isSpecial: true)
        selected.isSuspend = method.isSuspend
        guard receiverOwner.name != owner.name else { return selected }

        // invokespecial on an interface default is only legal when the
        // containing class directly inherits that interface. Relocated
        // interface-companion initializers run on the outer interface, so call
        // a synthetic static bridge on the companion instead; the bridge is in
        // the companion class and can legally perform the super call.
        let key = receiverOwner.name + "|" + target + "|" + method.name + method.descriptor
        if let bridge = program.interfaceSuperBridges[key] { return bridge }
        let receiverType = JVMValueType.reference(receiverOwner.name, nullable: false)
        let bridgeParameters = [receiverType] + method.parameters
        let bridgeDescriptor = "(" + bridgeParameters.map(\.descriptor).joined() + ")" + method.result.descriptor
        let bridgeName = "access$super$" + method.name + "$" + String(program.interfaceSuperBridges.count)
        var locals: [JVMValue] = [], slot = 0
        for type in bridgeParameters {
            locals.append(JVMValue(slot: slot, type: type))
            slot += type.width
        }
        var bridgeResult: JVMValue?
        if method.result != .unit {
            bridgeResult = JVMValue(slot: slot, type: method.result)
            locals.append(bridgeResult!)
        }
        let bridgeFunction = program.rawFunction(
            receiverOwner.name,
            name: bridgeName,
            parameters: bridgeParameters,
            result: method.result,
            access: 0x1009,
            locals: locals,
            instructions: [
                .foreignCall(selected, receiver: locals[0], arguments: Array(locals.dropFirst().prefix(method.parameters.count)), result: bridgeResult),
                .returnValue(bridgeResult),
            ]
        )
        program.syntheticFunctions[receiverOwner.name, default: []].append(bridgeFunction)
        var bridge = JVMForeignMethod(owner: receiverOwner.name, name: bridgeName, descriptor: bridgeDescriptor, parameters: bridgeParameters, result: method.result, isStatic: true, isInterface: false, isAbstract: false)
        bridge.takesReceiverAsArgument = true
        bridge.isSuspend = method.isSuspend
        program.interfaceSuperBridges[key] = bridge
        return bridge
    }
    func implicitPropertyReceiver(_ property: JVMProperty, at id: ExprID) throws -> JVMValue {
        if property.getter.parameters.isEmpty || property.getter.composePropertyABI(hasReceiver: false) { return try instance(id) }
        guard let receiver = implicitExtensionReceiver(id) else { throw fail("Missing JVM extension property receiver.", id) }
        return receiver
    }

    private func propertyDispatch(_ property: JVMProperty, receiver: JVMValue, at id: ExprID) throws -> JVMValue? {
        let getter = property.getter
        if getter.isStatic { return nil }
        // A Compose-lowered member getter takes only the Composer and its
        // changed mask; it still dispatches on the ordinary member receiver.
        if getter.parameters.isEmpty || getter.composePropertyABI(hasReceiver: false) { return receiver }
        let bindings = program.sema.bindings
        if let symbol = bindings.extensionPropertyGetterCalls[id]?.dispatchReceiverSymbol
            ?? bindings.callBinding(for: id)?.dispatchReceiverSymbol {
            if let bound = contextualReceivers[symbol] {
                return try convert(bound, to: .reference(getter.owner, nullable: false))
            }
            if let plan = program.classes[symbol], plan.isObject { return try singleton(plan) }
        }
        if let thisValue, !beforeDelegation, isMemberReceiver(thisValue, owner: getter.owner) { return thisValue }
        if let plan = program.classes.values.first(where: { $0.name == getter.owner }) {
            if let bound = contextualReceivers[plan.symbol] { return bound }
            if plan.isObject { return try singleton(plan) }
        }
        throw fail("Missing JVM dispatch receiver for member extension property.", id)
    }

    func readProperty(_ property: JVMProperty, receiver: JVMValue, at id: ExprID, special: Bool, superReceiver: ExprID? = nil) throws -> JVMValue {
        if let literal = property.field?.constantValue { return try constant(literal, property.type) }
        if property.isDirectField, let field = property.field {
            let result = try value(property.type)
            instructions.append(.getStatic(field, result)); return result
        }
        if property.isImportedField || property.accessesForeignField || property.usesPrivateBackingField || property.usesAuthoredFieldAccess,
           let field = property.field {
            let result = try value(field.type)
            instructions.append(field.access & 8 != 0 ? .getStatic(field, result) : .getField(field, receiver, result))
            return result
        }
        var getter = property.getter
        if special { getter = try superMethod(getter, receiver: superReceiver) }
        let result = try value(getter.result)
        let arguments: [JVMValue]
        if !getter.isStatic, getter.composePropertyABI(hasReceiver: false) {
            guard let composer = activeComposer else {
                throw fail("JVM @Composable property requires an active Composer.")
            }
            arguments = [composer, try constant(.int(0), .int)]
        } else {
            arguments = try getter.parameters.first.map { [try convert(receiver, to: $0)] } ?? []
        }
        let dispatch = try propertyDispatch(property, receiver: receiver, at: id)
        instructions.append(.foreignCall(getter, receiver: dispatch, arguments: arguments, result: result))
        if getter.result.referenceName == "java/lang/Class", case .named("kotlin/reflect/KClass", _, _)? = property.kotlinType {
            return try jdkCall("kotlin/jvm/JvmClassMappingKt", "getKotlinClass", [getter.result], .reference("kotlin/reflect/KClass", nullable: false), arguments: [result])!
        }
        if getter.result.referenceName == "[Ljava/lang/Class;", case let .named("kotlin/Array", arguments, _)? = property.kotlinType,
           case .named("kotlin/reflect/KClass", _, _)? = arguments.first?.type {
            let element: JVMValueType = .reference("kotlin/reflect/KClass", nullable: false)
            let array = try value(.reference("[Lkotlin/reflect/KClass;", nullable: false)), count = try value(.int)
            instructions.append(.arrayLength(result, count))
            instructions.append(.newArray(element, count: count, result: array))
            let index = try constant(.int(0), .int), loop = label(), end = label(), check = try value(.boolean)
            mark(loop); instructions += [.binary(.lessThan, index, count, check), .jumpIfFalse(check, end)]
            let klass = try value(.reference("java/lang/Class", nullable: false))
            instructions.append(.arrayGet(result, index, klass))
            let mapped = try jdkCall("kotlin/jvm/JvmClassMappingKt", "getKotlinClass", [klass.type], element, arguments: [klass])!
            instructions.append(.arraySet(array, index, mapped))
            instructions.append(.binary(.add, index, try constant(.int(1), .int), index))
            jump(loop); mark(end); return array
        }
        return try convert(result, to: property.type)
    }
    func writeProperty(_ property: JVMProperty, receiver: JVMValue, value source: JVMValue, at id: ExprID, initializing: Bool = false, special: Bool = false, superReceiver: ExprID? = nil) throws {
        if property.isImportedField, let field = property.field {
            let converted = try convert(source, to: field.type)
            if field.access & 8 != 0 {
                instructions.append(.putStatic(field, converted))
            } else {
                instructions.append(.putField(field, receiver, converted))
            }
            return
        }
        let converted = try convert(source, to: property.type)
        if property.isDirectField, let field = property.field, field.access & 16 == 0 {
            instructions.append(.putStatic(field, converted)); return
        }
        if property.accessesForeignField || property.usesPrivateBackingField || property.usesAuthoredFieldAccess,
           let field = property.field,
           field.access & 0x0010 == 0 || (initializing && !property.usesAuthoredFieldAccess) {
            instructions.append(field.access & 8 != 0 ? .putStatic(field, converted) : .putField(field, receiver, converted))
            return
        }
        if initializing, property.setter == nil, receiver.slot == thisValue?.slot, let field = property.field,
           field.owner == owner?.name || (reference.name == "<clinit>" && field.access & 0x0018 == 0x0018
               && field.owner == staticInitializerOwner && property.getter.owner == owner?.name) {
            instructions.append(field.access & 8 != 0 ? .putStatic(field, converted) : .putField(field, receiver, converted))
            return
        }
        guard var setter = property.setter else { throw fail("JVM val has no setter.") }
        if special {
            setter = try superMethod(setter, receiver: superReceiver)
        } else if setter.isProtected, !setter.isStatic, let receiverName = receiver.type.referenceName,
                  isMemberReceiver(receiver, owner: setter.owner) {
            // An inherited bean getter can be declared on a base class with
            // a protected setter. Use the accessible virtual override on
            // the receiver's class when it makes that same setter public.
            var current: String? = receiverName
            var visited: Set<String> = []
            while let name = current, name != setter.owner, visited.insert(name).inserted {
                if let override = context.jvmImports?.classes[name]?.methods.first(where: {
                    !$0.isStatic && !$0.isProtected && $0.name == setter.name && $0.descriptor == setter.descriptor
                }) {
                    setter = override
                    break
                }
                current = context.jvmImports?.classes[name]?.superclass
                    ?? program.classes.values.first(where: { $0.name == name })?.superclass
            }
        }
        var arguments: [JVMValue] = []
        if setter.parameters.count == 2 {
            arguments.append(try convert(receiver, to: setter.parameters[0]))
        }
        guard let valueType = setter.parameters.last else { throw fail("JVM property setter has no value parameter.") }
        arguments.append(try convert(converted, to: valueType))
        let dispatch = setter.takesReceiverAsArgument ? nil : try propertyDispatch(property, receiver: receiver, at: id)
        instructions.append(.foreignCall(setter, receiver: dispatch, arguments: arguments, result: nil))
    }
    func propertyCompound(_ property: JVMProperty, receiver: JVMValue, op: CompoundAssignOp, rhs: ExprID, id: ExprID, special: Bool = false, superReceiver: ExprID? = nil) throws -> JVMValue? {
        let originalReceiver = receiver, receiver = try value(receiver.type)
        instructions.append(.copy(originalReceiver, receiver))
        let left = try arena.incrementDecrementCachedValue(for: id).map(requireValue)
            ?? readProperty(property, receiver: receiver, at: id, special: special, superReceiver: superReceiver)
        if let call = try resolvedCompoundCall(op, receiver: left, rhs: rhs, id: id) {
            if !call.mutatesReceiver, let result = call.value, !terminated {
                try writeProperty(property, receiver: receiver, value: result, at: id, special: special, superReceiver: superReceiver)
            }
            return nil
        }
        if arena.isIncrementDecrement(id), op == .plusAssign || op == .minusAssign,
           let result = try resolvedIncrementDecrementValue(receiver: left, id: id, expectedResult: left.type) {
            try writeProperty(property, receiver: receiver, value: result, at: id, special: special, superReceiver: superReceiver)
            return arena.incrementDecrementReturnsValue(id) ? result : nil
        }
        let right = try compoundOperand(rhs, target: left.type)
        if terminated { return nil }
        guard try permitsCompound(left.type, right.type) else { throw fail("Unsupported JVM property compound conversion.", id) }
        let result = try value(left.type)
        try compoundInstruction(TypeCheckHelpers().compoundAssignToBinaryOp(op), left, right, result)
        try writeProperty(property, receiver: receiver, value: result, at: id, special: special, superReceiver: superReceiver)
        return arena.incrementDecrementReturnsValue(id) ? result : nil
    }
}

extension JVMProgramBuilder {
    func emitAccessors(_ plan: JVMClassPlan, _ propertyID: DeclID, _ declaration: PropertyDecl, _ property: JVMProperty) throws -> [JVMFunction] {
        let propertySymbol = sema.bindings.declSymbol(for: propertyID)
        var accessorTypeParameters: [JVMTypeParameter] = []
        if !declaration.typeParams.isEmpty {
            guard let propertySymbol,
                  let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol),
                  let signature = sema.symbols.functionSignature(for: getterSymbol) else {
                throw JVMFrontendError(message: "Missing JVM generic extension property signature.", range: declaration.range)
            }
            let propertyParameterSymbols = Array(signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount))
            accessorTypeParameters = try typeParameters(propertyParameterSymbols, declarations: declaration.typeParams)
        }
        var functions: [JVMFunction] = []
        for setter in [false, true] where !declaration.modifiers.contains(.const) && !property.usesPrivateBackingField && !property.isDirectField {
            guard let method = setter ? property.setter : property.getter else { continue }
            let accessor = setter ? declaration.setter : declaration.getter
            var modifiers = declaration.modifiers
            if let visibility = accessor?.visibility {
                modifiers.subtract([.public, .protected, .private, .internal])
                switch visibility {
                case .public: modifiers.insert(.public)
                case .protected: modifiers.insert(.protected)
                case .private: modifiers.insert(.private)
                case .internal: modifiers.insert(.internal)
                }
            }
            let parameter = ValueParamDecl(name: accessor?.parameterName ?? context.interner.intern("value"), type: declaration.type)
            let f = FunDecl(range: declaration.range, name: context.interner.intern(method.name), modifiers: modifiers, receiverType: declaration.receiverType,
                            valueParams: setter ? [parameter] : [], body: accessor?.body ?? .unit)
            let builder = JVMFunctionBuilder(program: self, declaration: f, reference: JVMFunctionReference(name: method.name, parameters: method.parameters, result: method.result), owner: plan)
            builder.functionSymbol = propertySymbol
            builder.isStaticBody = plan.isFacade
            builder.backingProperty = property
            if method.isAbstract {
                try builder.prepareParameters(); functions.append(builder.finish(abstract: true)); continue
            }
            if (accessor?.body ?? .unit) != .unit {
                functions.append(try builder.build()); continue
            }
            try builder.prepareParameters()
            let object = builder.thisValue
            if let field = property.delegateField, let symbol = property.delegateSymbol {
                let delegate = try builder.value(field.type)
                builder.instructions.append(plan.isFacade ? .getStatic(field, delegate) : .getField(field, object!, delegate))
                let token = try builder.delegateToken(symbol, plan: plan)
                if setter {
                    try builder.writeDelegate(delegate, symbol: symbol, token: token, source: builder.locals[plan.isFacade ? 0 : 1])
                    builder.instructions.append(.returnValue(nil))
                } else {
                    let result = try builder.readDelegate(delegate, symbol: symbol, token: token, type: property.type)
                    builder.instructions.append(.returnValue(result))
                }
            } else {
                guard let field = property.field else { throw JVMFrontendError(message: "JVM concrete default accessor needs a backing field.", range: declaration.range) }
                if setter {
                    let source = builder.locals[plan.isFacade ? 0 : 1]
                    let stored = try builder.convert(source, to: field.type)
                    builder.instructions += [field.access & 8 != 0 ? .putStatic(field, stored) : .putField(field, object!, stored), .returnValue(nil)]
                } else {
                    let stored = try builder.value(field.type)
                    builder.instructions.append(field.access & 8 != 0 ? .getStatic(field, stored) : .getField(field, object!, stored))
                    let result = try builder.convert(stored, to: property.type)
                    if declaration.modifiers.contains(.lateinit) { _ = try builder.checkLateinit(result, name: property.name) }
                    builder.instructions.append(.returnValue(result))
                }
            }
            functions.append(builder.finish())
        }
        var decorated = try functions.map { function in
            var f = function
            if let symbol = propertySymbol {
                f.annotations = try annotations(for: symbol, target: function.reference.result == .unit ? "set" : "get")
                applyDeprecation(try annotations(for: symbol, target: nil) + annotations(for: symbol, target: "property") + f.annotations, to: &f)
                if function.reference.result == .unit {
                    f.parameterAnnotations = (property.kotlinReceiver == nil ? [] : [[]])
                        + [try annotations(for: symbol, target: "setparam")]
                }
            }
            if plan.isFacade { f.access = (f.isPrivate ? 2 : 1) | 8 | 16; f.isSynthetic = false }
            f.typeParameters = accessorTypeParameters
            let setter = f.reference.result == .unit
            if let symbol = propertySymbol {
                // Keep an explicit accessor name through value-class lowering (which would hash it).
                f.jvmName = try explicitAccessorJvmName(for: symbol, target: setter ? "set" : "get")
                // Kotlin consumers also consult the binary annotation when selecting
                // an explicitly renamed accessor, even with a metadata JVM signature.
                if let name = f.jvmName {
                    f.annotations.append(JVMAnnotation(descriptor: "Lkotlin/jvm/JvmName;", values: [("name", .constant(.string(name)))], visible: false))
                }
                f.isSynchronized = try annotationRecords(for: symbol).contains {
                    $0.annotationFQName == KnownCompilerAnnotation.jvmSynchronized.qualifiedName
                        && $0.useSiteTarget == (setter ? "set" : "get")
                }
            }
            if declaration.receiverType != nil {
                f.javaParameters.append(JVMMethodParameter("$this$" + property.name))
            }
            if setter {
                let name = declaration.setter?.parameterName.map(context.interner.resolve) ?? "<set-?>"
                f.javaParameters.append(JVMMethodParameter(name))
            }
            let syntheticTarget = setter ? "set" : "get"
            if let symbol = propertySymbol,
               sema.symbols.annotations(for: symbol).contains(where: { $0.annotationFQName == KnownCompilerAnnotation.jvmSynthetic.qualifiedName && $0.useSiteTarget == syntheticTarget }) {
                f.access = (f.access ?? 0) | 0x1000
            }
            f.kotlinParameters = setter ? [property.kotlinType].compactMap { $0 } : []
            f.kotlinResult = setter ? .named("kotlin/Unit", [], nullable: false) : property.kotlinType
            let receiverSignature = property.receiverGenericSignature ?? property.getter.parameters.first?.descriptor ?? ""
            let typeParameterSignature = accessorTypeParameters.isEmpty
                ? ""
                : "<" + accessorTypeParameters.map(\.signature).joined() + ">"
            f.genericSignature = typeParameterSignature + (setter
                ? "(" + receiverSignature + (property.genericSignature ?? property.type.descriptor) + ")V"
                : "(" + receiverSignature + ")" + (property.genericSignature ?? property.type.descriptor))
            if plan.isAnnotation { f.genericSignature = f.genericSignature?.replacingOccurrences(of: "Lkotlin/reflect/KClass", with: "Ljava/lang/Class") }
            return f
        }
        if let carrier = property.annotationsMethod, let symbol = propertySymbol {
            var locals: [JVMValue] = [], slot = 0
            for type in carrier.parameters {
                locals.append(JVMValue(slot: slot, type: type)); slot += type.width
            }
            var f = rawFunction(plan.name, name: carrier.name, parameters: carrier.parameters, result: .unit, access: access(declaration.modifiers) | 0x1008, locals: locals, instructions: [.returnValue(nil)])
            f.annotations = try annotations(for: symbol, target: nil) + annotations(for: symbol, target: "property")
            decorated.append(f)
        }
        return decorated
    }
    func constructorDelegationMethod(_ symbol: SymbolID) -> JVMForeignMethod? {
        if let method = methods[symbol] ?? context.jvmImports?.method(for: symbol) ?? builtinMethod(symbol) {
            return method
        }
        // A source-free protected constructor may belong to a real
        // classfile that the declaration catalog already covers. Ordinary
        // constructor calls must not gain access through this delegation-only
        // query. Match only the exact zero-argument physical declaration.
        guard let declaration = sema.symbols.symbol(symbol),
              declaration.kind == .constructor, declaration.declSite == nil,
              declaration.flags.contains(.synthetic),
              declaration.visibility == .public || declaration.visibility == .protected,
              let signature = sema.symbols.functionSignature(for: symbol),
              signature.parameterTypes.isEmpty,
              let parent = sema.symbols.parentSymbol(for: symbol),
              classes[parent] == nil,
              let owner = try? className(parent),
              let imports = context.jvmImports,
              let info = imports.hierarchyClassInfo(owner), !info.isInterface
        else { return nil }
        let candidates = info.methods.filter {
            $0.owner == owner && $0.isSubclassAccessibleConstructor && $0.descriptor == "()V"
                && !$0.isStatic && !$0.isHiddenByDeprecation
        }
        return candidates.count == 1 ? candidates[0] : nil
    }
    func emitConstructor(_ plan: JVMClassPlan, _ symbol: SymbolID, _ declaration: ConstructorDecl, primary: Bool) throws -> JVMFunction {
        let method = methods[symbol]!
        let hidden = plan.captures.map { ValueParamDecl(name: context.interner.intern($0.field.name), type: nil) }
            + (plan.isEnum ? [ValueParamDecl(name: context.interner.intern("$name"), type: nil), ValueParamDecl(name: context.interner.intern("$ordinal"), type: nil)] : (plan.isInner ? [ValueParamDecl(name: context.interner.intern("$outer"), type: nil)] : []))
        let f = FunDecl(range: declaration.range, name: context.interner.intern("<init>"), modifiers: declaration.modifiers, valueParams: hidden + declaration.valueParams, body: declaration.body)
        let builder = JVMFunctionBuilder(program: self, declaration: f, reference: JVMFunctionReference(name: "<init>", parameters: (plan.isEnum ? [.string, .int] : []) + method.parameters, result: .unit), owner: plan)
        try builder.prepareParameters(); builder.beforeDelegation = true
        // Constructor slots may begin with enclosing-instance, enum or
        // captured parameters. Bind the actual source parameters by symbol
        // so an object initializer captures only the parameters it uses.
        if let signature = sema.symbols.functionSignature(for: symbol) {
            for (parameter, parameterSymbol) in zip(declaration.valueParams, signature.valueParameterSymbols) {
                builder.scopes[0][parameter.name]?.symbol = parameterSymbol
            }
        }
        if plan.isInner, let outer = plan.outer { try builder.bindEnclosingInstance(classes[outer]!, value: builder.locals[1]) }
        let object = builder.thisValue!
        let captureInputs = Array(builder.locals.dropFirst().prefix(plan.captures.count))
        for (capture, input) in zip(plan.captures, captureInputs) { builder.instructions.append(.putField(capture.field, object, input)) }
        if !plan.captures.isEmpty { try builder.bindCaptureValues(plan.captures, values: captureInputs) }
        let target = sema.bindings.constructorDelegationTarget(for: symbol)
        let arguments = primary ? (plan.declaration?.superTypeEntries.first(where: { !$0.constructorArgs.isEmpty })?.constructorArgs ?? []) : (declaration.delegationCall?.args ?? [])
        let initializesEnumBase = plan.isEnum && (primary || declaration.delegationCall == nil)
        let delegate: JVMForeignMethod
        if initializesEnumBase {
            delegate = JVMForeignMethod(owner: "java/lang/Enum", name: "<init>", descriptor: "(Ljava/lang/String;I)V", parameters: [.string, .int], result: .reference("java/lang/Enum", nullable: false), isStatic: false, isInterface: false, isAbstract: false)
        } else if plan.isJvmRecord, let target, let method = constructorDelegationMethod(target), method.owner == plan.name {
            delegate = method
        } else if plan.isJvmRecord {
            delegate = JVMForeignMethod(owner: "java/lang/Record", name: "<init>", descriptor: "()V", parameters: [], result: .reference("java/lang/Record", nullable: false), isStatic: false, isInterface: false, isAbstract: false)
        } else if let target, let method = constructorDelegationMethod(target) { delegate = method }
        else if arguments.isEmpty, let target, sema.symbols.symbol(target)?.flags.contains(.synthetic) == true,
                let parent = sema.symbols.parentSymbol(for: target), let base = classes[parent], base.name == plan.superclass,
                let emitted = base.constructors.compactMap({ methods[$0.0] }).first(where: { $0.parameters.isEmpty }) {
            delegate = emitted
        }
        else {
            guard arguments.isEmpty, plan.superclass == "java/lang/Object" else { throw JVMFrontendError(message: "Missing JVM superclass constructor binding.", range: declaration.range) }
            delegate = objectConstructor()
        }
        guard delegate.isConstructor else { throw JVMFrontendError(message: "Invalid JVM constructor delegation.") }
        var selected = delegate
        var values: [JVMValue]
        if initializesEnumBase { values = [builder.locals[1], builder.locals[2]] }
        else {
            let binding = sema.bindings.constructorDelegationCallBinding(for: symbol)
            let delegatePlan = classes.values.first { $0.name == delegate.owner }
            let prefix: [JVMValue]
            let parameters: [JVMValueType]
            if plan.isEnum {
                prefix = [builder.locals[1], builder.locals[2]]
                parameters = delegate.parameters
            } else {
                prefix = try delegatePlan?.isInner == true ? [builder.enclosingInstance(delegatePlan!.outer!)] : []
                parameters = Array(delegate.parameters.dropFirst(prefix.count))
            }
            let ordered = try builder.arguments(arguments, binding: binding, parameters: parameters, declarations: target.flatMap { sourceParameters[$0] })
            values = prefix + ordered.values
            let hasDefaultArguments = ordered.masks.contains(where: { $0 != 0 })
            if hasDefaultArguments {
                values += try builder.maskArguments(ordered.masks, constructor: true)
            }
            if plan.isEnum || hasDefaultArguments {
                let params = values.map(\.type)
                selected = JVMForeignMethod(owner: delegate.owner, name: "<init>", descriptor: "(" + params.map(\.descriptor).joined() + ")V", parameters: params, result: delegate.result, isStatic: false, isInterface: false, isAbstract: false)
            }
        }
        if let field = try outerField(plan), delegate.owner != plan.name { builder.instructions.append(.putField(field, object, builder.locals[1])) }
        builder.instructions.append(.foreignCall(selected, receiver: object, arguments: values, result: nil))
        builder.beforeDelegation = false
        if primary || delegate.owner != plan.name {
            if primary {
                for parameter in declaration.valueParams where parameter.isProperty {
                    guard let property = plan.properties.first(where: { $0.2.name == context.interner.resolve(parameter.name) })?.2, let field = property.field else { throw JVMFrontendError(message: "Missing primary constructor backing field.") }
                    builder.instructions.append(.putField(field, object, try builder.lookup(parameter.name).value))
                }
            }
            try emitClassDelegates(plan, builder: builder, object: object)
            if primary {
                for parameter in declaration.valueParams where parameter.isProperty { builder.scopes[0].removeValue(forKey: parameter.name) }
            }
            try emitInitializers(plan, builder: builder, object: object)
        }
        try builder.statements(declaration.body)
        if !builder.terminated { builder.instructions.append(.returnValue(nil)) }
        var function = builder.finish(constructor: true)
        function.isSecondaryConstructor = !primary
        function.parameterDefaultFlags = declaration.valueParams.map(\.hasDefaultValue)
        let metadataDeclaration = FunDecl(
            range: declaration.range,
            name: context.interner.intern("<init>"),
            modifiers: declaration.modifiers,
            valueParams: declaration.valueParams,
            body: declaration.body
        )
        function = try describe(
            function,
            signature: sema.symbols.functionSignature(for: symbol)!,
            parameters: [],
            sourceDeclaration: (symbol, metadataDeclaration)
        )
        if plan.isEnum {
            function.access = 0; function.isPrivate = true; function.parameterNames = declaration.valueParams.map { context.interner.resolve($0.name) }; function.kotlinParameterOffset = 2
            function.genericSignature = "(Ljava/lang/String;I" + String(function.genericSignature!.dropFirst())
            function.javaParameters.insert(contentsOf: [
                JVMMethodParameter("$enum$name", access: 0x1000),
                JVMMethodParameter("$enum$ordinal", access: 0x1000),
            ], at: 0)
        } else if plan.isInner {
            function.kotlinParameterOffset = 1; function.parameterNames = declaration.valueParams.map { context.interner.resolve($0.name) }
            function.javaParameters.insert(JVMMethodParameter("this$0", access: 0x8000), at: 0)
        } else {
            if !plan.captures.isEmpty {
                function.kotlinParameterOffset = plan.captures.count
                function.parameterNames = declaration.valueParams.map { context.interner.resolve($0.name) }
            }
            if plan.modifiers.contains(.sealed), declaration.modifiers.isEmpty { function.access = 4 }
        }
        return function
    }
    func bridges(_ plan: JVMClassPlan, functions: [JVMFunction]) throws -> [JVMFunction] {
        var parents: [JVMForeignMethod] = []
        var specializedParameters: [String: [JVMValueType]] = [:]
        func substitute(_ id: TypeID, _ mapping: [SymbolID: TypeID], resolving: Set<SymbolID> = []) -> TypeID {
            switch sema.types.kind(of: id) {
            case let .typeParam(p):
                let mapped: TypeID
                if let replacement = mapping[p.symbol] {
                    mapped = replacement
                } else if !resolving.contains(p.symbol), let bound = sema.symbols.typeParameterUpperBound(for: p.symbol) {
                    // Method parameters may be bounded by a substituted class
                    // parameter. Match bridges using that specialized erasure.
                    mapped = substitute(bound, mapping, resolving: resolving.union([p.symbol]))
                } else { return id }
                return p.nullability == .nullable ? sema.types.makeNullable(mapped) : mapped
            case let .classType(t):
                return sema.types.make(.classType(ClassType(classSymbol: t.classSymbol, args: t.args.map { $0.mapTypes { substitute($0, mapping, resolving: resolving) } }, nullability: t.nullability)))
            default: return id
            }
        }
        func parameterType(_ id: TypeID, _ mapping: [SymbolID: TypeID]) throws -> JVMValueType {
            let mapped = try type(substitute(id, mapping))
            if case let .typeParam(parameter) = sema.types.kind(of: id), mapping[parameter.symbol] == nil {
                return mapped.boxedCarrier
            }
            return mapped
        }
        // A vararg signature carries the component type, while the erased
        // method parameter is an array of the specialized component.
        func specializedParameterTypes(of signature: FunctionSignature, receiver: [TypeID], mapping: [SymbolID: TypeID]) throws -> [JVMValueType] {
            try (receiver + signature.parameterTypes).enumerated().map { index, parameter in
                let specialized = try parameterType(parameter, mapping)
                let valueIndex = index - receiver.count
                guard valueIndex >= 0,
                      signature.valueParameterIsVararg.indices.contains(valueIndex),
                      signature.valueParameterIsVararg[valueIndex]
                else { return specialized }
                return .reference("[" + specialized.descriptor, nullable: false)
            }
        }
        var specializationVisited: Set<SymbolID> = []
        func specialize(_ symbol: SymbolID, mapping: [SymbolID: TypeID]) throws {
            guard specializationVisited.insert(symbol).inserted else { return }
            if let parent = classes[symbol] {
                for (decl, method) in parent.methods {
                    if let id = (parent.declaration?.memberFunctions ?? parent.interface!.memberFunctions).first(where: { if case let .funDecl(f) = ast.arena.decl($0) { return f.range == decl.range }; return false }),
                       let member = sema.bindings.declSymbol(for: id), let signature = sema.symbols.functionSignature(for: member) {
                        let receiver = extensionSymbols.contains(member) ? [signature.receiverType].compactMap { $0 } : []
                        specializedParameters[method.owner + method.name + method.descriptor] = try specializedParameterTypes(of: signature, receiver: receiver, mapping: mapping)
                    }
                }
                for (id, _, property) in parent.properties {
                    if let member = sema.bindings.declSymbol(for: id), let source = sema.symbols.propertyType(for: member) {
                        specializedParameters[property.getter.owner + property.getter.name + property.getter.descriptor] = []
                        if let setter = property.setter { specializedParameters[setter.owner + setter.name + setter.descriptor] = [try type(substitute(source, mapping))] }
                    }
                }
            }
            if classes[symbol] == nil {
                for child in sema.symbols.children(of: symbol) {
                    guard let signature = sema.symbols.functionSignature(for: child) else { continue }
                    var method = methods[child] ?? collectionInterfaceMethods[child]
                        ?? context.jvmImports?.method(for: child) ?? textLibraryMethods[child]?.method
                    if method == nil, let sourceName = try? className(symbol),
                       let childSymbol = sema.symbols.symbol(child) {
                        let owner = JVMClasspathIndex.builtinName(sourceName) ?? sourceName
                        let name = context.interner.resolve(childSymbol.name)
                        let candidates = (context.jvmImports?.classes[owner]?.methods ?? [])
                            .map { $0.logicalSuspendMethod ?? $0 }
                            .filter {
                                !$0.isStatic && !$0.isConstructor && $0.name == name
                                    && $0.isSuspend == signature.isSuspend
                                    && $0.parameters.count == signature.parameterTypes.count
                            }
                        if candidates.count == 1 { method = candidates[0] }
                    }
                    if let method {
                        specializedParameters[method.owner + method.name + method.descriptor] = try specializedParameterTypes(of: signature, receiver: [], mapping: mapping)
                    }
                }
            }
            for parent in sema.symbols.directSupertypes(for: symbol) {
                let parameters = sema.types.nominalTypeParameterSymbols(for: parent)
                let args = sema.symbols.supertypeTypeArgs(for: symbol, supertype: parent)
                var next: [SymbolID: TypeID] = [:]
                for (parameter, arg) in zip(parameters, args) {
                    switch arg { case let .invariant(t), let .out(t), let .in(t): next[parameter] = substitute(t, mapping); case .star: break }
                }
                try specialize(parent, mapping: next)
            }
        }
        try specialize(plan.symbol, mapping: [:])
        var visited: Set<SymbolID> = []
        func visit(_ symbol: SymbolID) {
            guard visited.insert(symbol).inserted else { return }
            if let parent = classes[symbol] {
                parents += parent.methods.map { $0.1 }
                parents += parent.properties.flatMap { [$0.2.getter] + ($0.2.setter.map { [$0] } ?? []) }
            } else if let source = try? className(symbol) {
                let name = JVMClasspathIndex.builtinName(source) ?? source
                let foreignParents = context.jvmImports?.classes[name]?.methods.filter { !$0.isStatic && !$0.isConstructor }
                    ?? foreignMethodsOwned(by: name).filter { !$0.isStatic && !$0.isConstructor }.sorted { $0.name + $0.descriptor < $1.name + $1.descriptor }
                // Bridge matching works on the source signature. A classfile
                // suspend method already has its continuation and Object result;
                // compare the logical parameters and let coroutine lowering
                // restore that ABI when it emits the bridge.
                parents += foreignParents.map { $0.logicalSuspendMethod ?? $0 }
            }
            for next in sema.symbols.directSupertypes(for: symbol) { visit(next) }
        }
        for parent in sema.symbols.directSupertypes(for: plan.symbol) { visit(parent) }
        var bridges: [JVMFunction] = [], signatures = Set(functions.map { $0.reference.name + $0.reference.descriptor })
        let declaredPhysicalSignatures = Set(functions.map { function in
            let name = function.reference.name
            let physical = name.range(of: "$jvmName$").map { String(name[$0.upperBound...]) } ?? name
            return physical + function.reference.descriptor
        })
        let inheritedPhysicalAliases = Set(parents.compactMap { method -> String? in
            guard !method.isSpecial, !method.isStatic, !method.isAbstract,
                  let alias = method.name.range(of: "$jvmName$") else { return nil }
            return String(method.name[alias.upperBound...]) + method.descriptor
        })
        let inheritedFinalSignatures = Set(parents.filter(\.isFinal).map { $0.name + $0.descriptor })
        var implementations = functions
        func dispatchKey(_ name: String, _ parameters: [JVMValueType]) -> String { name + "(" + parameters.map(\.descriptor).joined() + ")" }
        var selected = Set(functions.filter { !$0.isConstructor }.map { dispatchKey($0.reference.name, $0.reference.parameters) })
        // A concrete inherited class method can satisfy a new interface with
        // a covariant return type. Its bridge belongs to this implementing
        // class even though the implementation itself is declared upstream.
        for inherited in parents.filter({ !$0.isInterface }) + parents.filter({ $0.isInterface }) where !inherited.isSpecial && !inherited.isConstructor && !inherited.isStatic {
            guard selected.insert(dispatchKey(inherited.name, inherited.parameters)).inserted, !inherited.isAbstract else { continue }
            var implementation = JVMFunction(reference: JVMFunctionReference(name: inherited.name, parameters: inherited.parameters, result: inherited.result), isPrivate: false, locals: [], parameterCount: 0, instructions: [], parameterNames: inherited.parameters.indices.map { "p\($0)" }, isInternal: false)
            implementation.isSuspend = inherited.isSuspend
            implementations.append(implementation)
        }
        func matchesSourceName(_ parent: JVMForeignMethod, _ function: JVMFunction) -> Bool {
            let name = function.sourceName ?? function.reference.name
            if parent.owner == "java/util/List", parent.name == "remove" {
                // Kotlin's element removal and indexed removal are distinct
                // overloads even when their specialized parameter is Int.
                return name == (parent.parameters == [.int] ? "removeAt" : "remove")
            }
            return parent.name == name
        }
        for function in implementations where !function.isConstructor && !function.isPrivate && (!function.isAbstract || plan.isInterface) {
            let ref = function.reference
            for parent in parents where !parent.isFinal && !parent.isSpecial && parent.isSuspend == function.isSuspend && matchesSourceName(parent, function) &&
                (specializedParameters[parent.owner + parent.name + parent.descriptor] ?? parent.parameters).map(\.descriptor) == ref.parameters.map(\.descriptor) && parent.descriptor != ref.descriptor {
                // An interface may inherit a covariant abstract member. Its
                // erased default bridge must dispatch to that member at runtime.
                if function.isAbstract && (ref.result.referenceName == nil || parent.result.referenceName == nil) { continue }
                let returnsBoxedUnit = ref.result == .unit && parent.result.referenceName == "java/lang/Object"
                guard ((parent.result == .unit) == (ref.result == .unit) || returnsBoxedUnit), parent.parameters.count == ref.parameters.count else { throw JVMFrontendError(message: "Unsupported JVM override bridge.") }
                let boxedResult = ref.result.boxedCarrier
                if boxedResult != ref.result, parent.result.referenceName == "java/lang/Object",
                   JVMClasspathIndex.collectionNames.values.contains(parent.owner) {
                    let descriptor = "(" + ref.parameters.map(\.descriptor).joined() + ")" + boxedResult.descriptor
                    if !declaredPhysicalSignatures.contains(parent.name + descriptor),
                       !inheritedPhysicalAliases.contains(parent.name + descriptor),
                       !inheritedFinalSignatures.contains(parent.name + descriptor),
                       signatures.insert(parent.name + descriptor).inserted {
                        // Kotlin consumers call a boxed specialization of a
                        // collection element result as well as its Object bridge.
                        let b = try nominalBuilder(plan, name: parent.name, parameters: ref.parameters, result: boxedResult)
                        let result = try b.value(ref.result)
                        let call = JVMForeignMethod(owner: plan.name, name: ref.name, descriptor: ref.descriptor, parameters: ref.parameters, result: ref.result, isStatic: false, isInterface: plan.isInterface, isAbstract: false)
                        b.instructions.append(.foreignCall(call, receiver: b.thisValue!, arguments: Array(b.locals.dropFirst().prefix(ref.parameters.count)), result: result))
                        b.instructions.append(.returnValue(try b.convert(result, to: boxedResult)))
                        var boxed = b.finish(); boxed.access = 0x1041; bridges.append(boxed)
                    }
                }
                guard signatures.insert(parent.name + parent.descriptor).inserted else { continue }
                var locals = [JVMValue(slot: 0, type: .reference(plan.name, nullable: false))], slot = 1
                for type in parent.parameters { locals.append(JVMValue(slot: slot, type: type)); slot += type.width }
                let parameters = Array(locals.dropFirst())
                var instructions: [JVMInstruction] = [], arguments: [JVMValue] = []
                let collection = JVMClasspathIndex.collectionNames.values.contains(parent.owner)
                let rejected: JVMConstant?
                let rejectedArgumentIndex: Int?
                if parent.owner == "java/util/Map", parent.name == "getOrDefault", parent.result.referenceName != nil {
                    rejected = nil
                    rejectedArgumentIndex = 1
                } else if collection && ["contains", "remove", "containsKey", "containsValue"].contains(parent.name) && parent.result == .boolean {
                    rejected = .boolean(false)
                    rejectedArgumentIndex = nil
                } else if collection && ["indexOf", "lastIndexOf"].contains(parent.name) && parent.result == .int {
                    rejected = .int(-1)
                    rejectedArgumentIndex = nil
                } else if parent.owner == "java/util/Map" && ["get", "remove"].contains(parent.name) && parent.result.referenceName != nil {
                    rejected = .null
                    rejectedArgumentIndex = nil
                } else {
                    rejected = nil
                    rejectedArgumentIndex = nil
                }
                let hasRejectedResult = rejected != nil || rejectedArgumentIndex != nil
                var hasTypeBarrier = false
                var nextLabel = 1
                for (source, target) in zip(parameters, ref.parameters) {
                    if hasRejectedResult, source.type.referenceName == "java/lang/Object",
                       let expected = target.boxedCarrier.referenceName, expected != "java/lang/Object" {
                        // Collection lookup bridges reject unrelated element/key
                        // types without entering a specialized implementation.
                        let accepted = nextLabel; nextLabel += 1
                        if target.isNullable {
                            let null = JVMValue(slot: slot, type: source.type); slot += 1; locals.append(null)
                            let nonNull = JVMValue(slot: slot, type: .boolean); slot += 1; locals.append(nonNull)
                            instructions += [.constant(.null, null), .referenceCompare(.notEqual, source, null, nonNull), .jumpIfFalse(nonNull, accepted)]
                        }
                        let check = JVMValue(slot: slot, type: .boolean); slot += 1; locals.append(check)
                        instructions += [.instanceOf(source, expected, check), .jumpIfFalse(check, 0), .label(accepted)]
                        hasTypeBarrier = true
                    }
                    let converted = JVMValue(slot: slot, type: target); slot += target.width; locals.append(converted)
                    instructions.append(.copy(source, converted)); arguments.append(converted)
                }
                let result = ref.result == .unit ? nil : JVMValue(slot: slot, type: ref.result)
                if let result { slot += result.type.width; locals.append(result) }
                let returned = parent.result == .unit ? nil : JVMValue(slot: slot, type: parent.result)
                if let returned { slot += returned.type.width; locals.append(returned) }
                var call = JVMForeignMethod(owner: plan.name, name: ref.name, descriptor: ref.descriptor, parameters: ref.parameters, result: ref.result, isStatic: false, isInterface: plan.isInterface, isAbstract: false)
                call.isSuspend = parent.isSuspend
                instructions.append(.foreignCall(call, receiver: locals[0], arguments: arguments, result: result))
                if let result, let returned { instructions.append(.copy(result, returned)) }
                if returnsBoxedUnit, let returned {
                    let unitType = JVMValueType.reference("kotlin/Unit", nullable: false)
                    let unit = JVMValue(slot: slot, type: unitType); slot += 1; locals.append(unit)
                    instructions.append(.getStatic(JVMField(owner: "kotlin/Unit", name: "INSTANCE", type: unitType, access: 0x19), unit))
                    instructions.append(.copy(unit, returned))
                }
                instructions.append(.returnValue(returned))
                if hasTypeBarrier {
                    let fallback = JVMValue(slot: slot, type: parent.result); locals.append(fallback)
                    instructions.append(.label(0))
                    if let rejected {
                        instructions.append(.constant(rejected, fallback))
                    } else if let rejectedArgumentIndex, parameters.indices.contains(rejectedArgumentIndex) {
                        instructions.append(.copy(parameters[rejectedArgumentIndex], fallback))
                    }
                    instructions.append(.returnValue(fallback))
                }
                var bridge = JVMFunction(reference: JVMFunctionReference(name: parent.name, parameters: parent.parameters, result: parent.result), isPrivate: false, locals: locals, parameterCount: parent.parameters.count + 1, instructions: instructions, parameterNames: function.parameterNames, isInternal: false)
                bridge.owner = plan.name; bridge.access = 0x1041
                bridge.isSuspend = parent.isSuspend
                bridges.append(bridge)
            }
        }
        return bridges
    }
}

extension JVMFunctionBuilder {
    func statements(_ body: FunctionBody) throws {
        switch body {
        case let .block(statements, _):
            scopes.append([:]); defer { scopes.removeLast() }
            for statement in statements where !terminated { _ = try expression(statement, discarded: true) }
        case let .expr(expr, _): _ = try expression(expr, discarded: true)
        case .unit: break
        }
    }
}
