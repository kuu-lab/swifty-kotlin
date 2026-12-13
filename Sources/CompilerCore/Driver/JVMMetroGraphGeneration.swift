extension JVMProgramBuilder {
    func prepareMetroGraphs() throws {
        guard context.jvmImports?.metroDeclarationsFile != nil else { return }
        let factories = classes.values.filter {
            recordsContain($0.symbol, JVMMetro.sourcePackage + ".DependencyGraph.Factory")
        }.sorted { $0.name < $1.name }
        for factory in factories {
            let range = factory.interface?.range ?? factory.declaration?.range
            guard factory.isInterface, let parent = factory.outer, let graph = classes[parent], graph.isInterface,
                  recordsContain(parent, JVMMetro.sourcePackage + ".DependencyGraph") else {
                throw JVMFrontendError(message: "Metro factory must be an interface nested inside a dependency graph.", range: range)
            }
            let methods = declaredInterfaceMethods(factory).filter(\.isAbstract)
            guard methods.count == 1, let method = methods.first, !method.isSuspend,
                  method.result.referenceName == graph.name else {
                throw JVMFrontendError(message: "Metro factory must have one abstract method returning its dependency graph.", range: range)
            }
            let factorySymbol = factory.methodSymbols[jvmMemberKey(method)]
            let parameterSymbols = factorySymbol.flatMap { sema.symbols.functionSignature(for: $0)?.valueParameterSymbols } ?? []
            guard parameterSymbols.count == method.parameters.count else {
                throw JVMFrontendError(message: "Metro factory argument bindings are unavailable.", range: range)
            }
            let factoryMethod = try factorySymbol.map { try metroSourceMethod(method, symbol: $0) } ?? method
            guard factoryMethod.parameterAnnotations.count == method.parameters.count,
                  factoryMethod.parameterAnnotations.allSatisfy({ !$0.metro(JVMMetro.provides).isEmpty }) else {
                throw JVMFrontendError(message: "Metro factory arguments must declare @Provides instance bindings.", range: range)
            }

            let implementation = graph.name + "$Impl"
            let fields = method.parameters.enumerated().map { index, type in
                JVMField(owner: implementation, name: "input" + String(index), type: type, access: 0x0012)
            }
            let graphAnnotation = try annotations(for: graph.symbol, target: nil).metro(JVMMetro.graph).first
            let scope = graphAnnotation?.metroClass("scope")
            let additionalScopes = graphAnnotation?.metroClasses("additionalScopes") ?? []
            let excluded = Set(graphAnnotation?.metroClasses("excludes") ?? [])
            var bindings = try metroBindings(scope: scope, additionalScopes: additionalScopes, excluded: excluded)
            for (key, field) in zip(try metroDependencies(factoryMethod), fields) {
                bindings[key, default: []].append(JVMMetroBinding(recipe: .input(field), type: field.type, scope: nil))
            }
            let emitter = JVMMetroBindingEmitter(
                program: self, implementation: implementation, range: graph.interface!.range,
                scopes: Set([scope].compactMap { $0 } + additionalScopes), bindings: bindings, graphInterface: graph.name
            )
            let entries = try metroGraphMethods(graph.name, range: graph.interface?.range).map { method in
                try emitter.entry(method, key: metroBindingKey(method.metroTypes.result, annotations: method.annotations))
            }
            var graphClass = rawClass(implementation, interfaces: [graph.name] + emitter.extensionInterfaces, access: 0x0031,
                                      functions: [metroConstructor(implementation, fields: fields)] + entries + emitter.methods,
                                      fields: fields + emitter.fields)
            graphClass.outerName = graph.name
            graphClass.innerName = "Impl"
            graphClass.annotations = [JVMAnnotation(descriptor: JVMMetro.implementation)]
            let (factoryClass, instance) = try metroFactoryClass(factory, method: method, implementation: implementation)
            metroFactoryFields[factory.symbol] = instance
            metroClasses += [graphClass, factoryClass] + emitter.classes
        }
    }

    func metroGraphMethods(_ graph: String, range: SourceRange?) throws -> [JVMForeignMethod] {
        if let selected = try metroGraphMethodsUsingLean(graph, range: range) {
            return selected
        }
        return try legacyMetroGraphMethods(graph, range: range)
    }

    private func metroGraphMethodsUsingLean(_ graph: String, range: SourceRange?) throws -> [JVMForeignMethod]? {
        var ownerOrder = [graph]
        var ownerIndexes = [graph: 0]
        var ownerInputs: [(interfaces: [UInt64], methods: [(id: UInt64, key: String, isAbstract: Bool, isSuspend: Bool, parameterCount: UInt64, isUnit: Bool)])] = []
        var flatMethods: [JVMForeignMethod] = []
        var scanIndex = 0

        while scanIndex < ownerOrder.count {
            let owner = ownerOrder[scanIndex]
            scanIndex += 1
            let interfaceNames: [String]
            let declared: [JVMForeignMethod]
            if let source = classes.values.first(where: { $0.name == owner && $0.isInterface }) {
                interfaceNames = source.interfaces
                declared = try declaredInterfaceMethods(source).map { method in
                    if let symbol = source.methodSymbols[jvmMemberKey(method)] {
                        return try metroSourceMethod(method, symbol: symbol)
                    }
                    var method = method
                    if let property = source.properties.first(where: { jvmMemberKey($0.2.getter) == jvmMemberKey(method) }),
                       let symbol = sema.bindings.declSymbol(for: property.0) {
                        method.annotations = try annotations(for: symbol, target: "get")
                        method.genericSignature = "()" + (property.2.genericSignature ?? method.result.descriptor)
                    }
                    return method
                }
            } else if let info = context.jvmImports?.metroClassInfo(owner) {
                interfaceNames = info.interfaces
                declared = info.methods.filter { !$0.isStatic && !$0.isConstructor }
            } else {
                ownerInputs.append((interfaces: [], methods: []))
                continue
            }

            let interfaces = interfaceNames.map { name -> UInt64 in
                if let existing = ownerIndexes[name] { return UInt64(existing) }
                let index = ownerOrder.count
                ownerIndexes[name] = index
                ownerOrder.append(name)
                return UInt64(index)
            }
            var methods: [(id: UInt64, key: String, isAbstract: Bool, isSuspend: Bool, parameterCount: UInt64, isUnit: Bool)] = []
            for method in declared {
                let id = flatMethods.count
                flatMethods.append(method)
                methods.append((
                    id: UInt64(id),
                    key: jvmMemberKey(method),
                    isAbstract: method.isAbstract,
                    isSuspend: method.isSuspend,
                    parameterCount: UInt64(method.parameters.count),
                    isUnit: method.result == .unit
                ))
            }
            ownerInputs.append((interfaces: interfaces, methods: methods))
        }

        guard ownerInputs.count == ownerOrder.count,
              let outcome = LeanParser.metroEntrySelection(owners: ownerInputs)
        else { return nil }

        switch outcome {
        case .invalid(let id):
            guard id >= 0 && id < flatMethods.count else { return nil }
            let method = flatMethods[id]
            throw JVMFrontendError(
                message: "Unsupported Metro graph entry \(graph).\(method.name)\(method.descriptor).",
                range: range
            )
        case .success(let ids):
            guard ids.allSatisfy({ $0 >= 0 && $0 < flatMethods.count }) else { return nil }
            return ids.map { flatMethods[$0] }
        }
    }

    private func legacyMetroGraphMethods(_ graph: String, range: SourceRange?) throws -> [JVMForeignMethod] {
        var entries: [String: JVMForeignMethod] = [:]
        var pending = [graph]
        var visited: Set<String> = []
        while let owner = pending.popLast() {
            guard visited.insert(owner).inserted else { continue }
            let declared: [JVMForeignMethod]
            if let source = classes.values.first(where: { $0.name == owner && $0.isInterface }) {
                pending += source.interfaces.reversed()
                declared = try declaredInterfaceMethods(source).map { method in
                    if let symbol = source.methodSymbols[jvmMemberKey(method)] {
                        return try metroSourceMethod(method, symbol: symbol)
                    }
                    var method = method
                    if let property = source.properties.first(where: { jvmMemberKey($0.2.getter) == jvmMemberKey(method) }),
                       let symbol = sema.bindings.declSymbol(for: property.0) {
                        method.annotations = try annotations(for: symbol, target: "get")
                        method.genericSignature = "()" + (property.2.genericSignature ?? method.result.descriptor)
                    }
                    return method
                }
            } else if let info = context.jvmImports?.metroClassInfo(owner) {
                pending += info.interfaces.reversed()
                declared = info.methods.filter { !$0.isStatic && !$0.isConstructor }
            } else {
                continue
            }
            for method in declared where entries[jvmMemberKey(method)] == nil {
                entries[jvmMemberKey(method)] = method
            }
        }
        let methods = entries.values.filter(\.isAbstract).sorted { jvmMemberKey($0) < jvmMemberKey($1) }
        for method in methods where method.isSuspend || !method.parameters.isEmpty || method.result == .unit {
            throw JVMFrontendError(
                message: "Unsupported Metro graph entry \(graph).\(method.name)\(method.descriptor).",
                range: range
            )
        }
        return methods
    }

    func metroConstructor(_ owner: String, fields: [JVMField], access: UInt16 = 0) -> JVMFunction {
        let receiver = JVMValue(slot: 0, type: .reference(owner, nullable: false))
        var locals = [receiver]
        var instructions: [JVMInstruction] = [.foreignCall(objectConstructor(), receiver: receiver, arguments: [], result: nil)]
        var slot = 1
        for field in fields {
            let parameter = JVMValue(slot: slot, type: field.type)
            slot += field.type.width
            locals.append(parameter)
            instructions.append(.putField(field, receiver, parameter))
        }
        instructions.append(.returnValue(nil))
        return rawFunction(owner, name: "<init>", parameters: fields.map(\.type), result: .unit,
                           access: access, locals: locals, instructions: instructions, constructor: true)
    }

    private func metroFactoryClass(
        _ factory: JVMClassPlan, method: JVMForeignMethod, implementation: String
    ) throws -> (JVMClass, JVMField) {
        let owner = factory.name + "$Impl"
        let type = JVMValueType.reference(owner, nullable: false)
        let instance = JVMField(owner: owner, name: "INSTANCE", type: type, access: 0x0019)
        let singleton = JVMValue(slot: 0, type: type)
        let initialize = rawFunction(owner, name: "<clinit>", parameters: [], result: .unit, access: 0x0008,
                                     locals: [singleton], instructions: [
            .allocate(owner, singleton),
            .foreignCall(metroConstructorTarget(owner, parameters: []), receiver: singleton, arguments: [], result: nil),
            .putStatic(instance, singleton),
            .returnValue(nil),
        ])

        var slot = 1
        let arguments = method.parameters.map { type in
            defer { slot += type.width }
            return JVMValue(slot: slot, type: type)
        }
        let receiver = JVMValue(slot: 0, type: type)
        let graph = JVMValue(slot: slot, type: .reference(implementation, nullable: false))
        var create = rawFunction(owner, name: method.name, parameters: method.parameters, result: method.result,
                                 access: 0x0011, locals: [receiver] + arguments + [graph], instructions: [
            .allocate(implementation, graph),
            .foreignCall(metroConstructorTarget(implementation, parameters: method.parameters),
                         receiver: graph, arguments: arguments, result: nil),
            .returnValue(graph),
        ])
        create.checksParameters = false
        var output = rawClass(owner, interfaces: [factory.name], access: 0x0031,
                              functions: [metroConstructor(owner, fields: [], access: 0x0002), initialize, create],
                              fields: [instance])
        output.outerName = factory.name
        output.innerName = "Impl"
        output.annotations = [JVMAnnotation(descriptor: JVMMetro.implementation)]
        return (output, instance)
    }

    private func metroConstructorTarget(_ owner: String, parameters: [JVMValueType]) -> JVMForeignMethod {
        JVMForeignMethod(owner: owner, name: "<init>", descriptor: "(" + parameters.map(\.descriptor).joined() + ")V",
                         parameters: parameters, result: .reference(owner, nullable: false), isStatic: false,
                         isInterface: false, isAbstract: false)
    }
}
