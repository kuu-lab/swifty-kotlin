import Foundation

enum JVMForwardReceiver {
    case none
    case instance
    case parameter(Int)
}

func jvmMemberKey(_ method: JVMForeignMethod) -> String {
    method.name + method.descriptor
}

private struct JVMInterfaceDefaultCandidate {
    let method: JVMForeignMethod
    let owner: String
    let origin: SymbolID
    let isSource: Bool
    let isShadowed: Bool
}

extension JVMProgramBuilder {
    func sourceInterfaceParents(of symbol: SymbolID) -> [JVMClassPlan] {
        sema.symbols.directSupertypes(for: symbol).compactMap { parent in
            guard let plan = classes[parent], plan.isInterface else { return nil }
            return plan
        }
    }

    func sourceClassParents(of symbol: SymbolID) -> [JVMClassPlan] {
        sema.symbols.directSupertypes(for: symbol).compactMap { parent in
            guard let plan = classes[parent], !plan.isInterface else { return nil }
            return plan
        }
    }

    func declaredInterfaceMethods(_ plan: JVMClassPlan) -> [JVMForeignMethod] {
        plan.methods.map(\.1).filter { !$0.isSpecial } + plan.properties.flatMap { _, _, property in
            [property.getter] + (property.setter.map { [$0] } ?? [])
        }.filter { !$0.isSpecial }
    }

    func effectiveInterfaceMethods(_ plan: JVMClassPlan, visited: Set<SymbolID> = []) -> [String: JVMForeignMethod] {
        guard plan.isInterface, !visited.contains(plan.symbol) else { return [:] }
        let visited = visited.union([plan.symbol])
        var ownMethods: [String: JVMForeignMethod] = [:]
        for method in declaredInterfaceMethods(plan) {
            ownMethods[jvmMemberKey(method)] = method
        }
        let parentMaps = sourceInterfaceParents(of: plan.symbol).map { parent in
            effectiveInterfaceMethods(parent, visited: visited)
        }
        var keys: [String] = []
        var seen: Set<String> = []
        for key in ownMethods.keys.sorted() + parentMaps.flatMap({ $0.keys.sorted() }) {
            if seen.insert(key).inserted {
                keys.append(key)
            }
        }
        let ownerCount = 1 + parentMaps.count
        let rows: [[Bool]] = keys.map { key in
            [ownMethods[key] != nil] + parentMaps.map { $0[key] != nil }
        }
        let selection = LeanInterfaceMethodSelectionPlanner.authoritativeSelection(
            presenceMatrix: rows, ownerCount: ownerCount
        )
        var methods: [String: JVMForeignMethod] = [:]
        for (index, key) in keys.enumerated() {
            guard index < selection.count, let owner = selection[index] else { continue }
            if owner == 0 {
                methods[key] = ownMethods[key]
            } else if owner >= 1, owner <= parentMaps.count {
                methods[key] = parentMaps[owner - 1][key]
            }
        }
        return methods
    }

    func forwarder(
        owner: String,
        name: String,
        parameters: [JVMValueType],
        result: JVMValueType,
        access: UInt16,
        target: JVMForeignMethod,
        receiver: JVMForwardReceiver,
        argumentOffset: Int,
        includeInstanceInArguments: Bool = false,
        ownerIsInterface: Bool = false
    ) -> JVMFunction {
        let hasInstance = access & 8 == 0
        var locals: [JVMValue] = []
        var slot = 0
        if hasInstance {
            let instance = JVMValue(slot: slot, type: .reference(owner, nullable: false))
            locals.append(instance)
            slot += instance.type.width
        }
        for type in parameters {
            locals.append(JVMValue(slot: slot, type: type))
            slot += type.width
        }
        let explicitParameters = Array(locals.dropFirst(hasInstance ? 1 : 0))
        let targetReceiver: JVMValue?
        switch receiver {
        case .none: targetReceiver = nil
        case .instance: targetReceiver = locals.first
        case let .parameter(index): targetReceiver = explicitParameters[index]
        }
        let returned: JVMValue?
        if result == .unit {
            returned = nil
        } else {
            let value = JVMValue(slot: slot, type: result)
            locals.append(value)
            returned = value
        }
        var arguments = Array(explicitParameters.dropFirst(argumentOffset))
        if includeInstanceInArguments, let instance = locals.first {
            arguments.insert(instance, at: 0)
        }
        var function = rawFunction(
            owner,
            name: name,
            parameters: parameters,
            result: result,
            access: access,
            locals: locals,
            instructions: [
                .foreignCall(target, receiver: targetReceiver, arguments: arguments, result: returned),
                .returnValue(returned),
            ]
        )
        function.reference = JVMFunctionReference(name: name, parameters: parameters, result: result, owner: owner, ownerIsInterface: ownerIsInterface, isSuspend: target.isSuspend)
        function.isSuspend = target.isSuspend
        function.isMetadataHidden = true
        return function
    }

    func interfaceDefaultBridgeName(_ method: JVMForeignMethod) -> String {
        "access$" + method.name + "$jd"
    }

    func interfaceDefaultDispatchMethod(_ method: JVMForeignMethod, owner: String, special: Bool) -> JVMForeignMethod {
        var target = JVMForeignMethod(
            owner: owner,
            name: method.name,
            descriptor: method.descriptor,
            parameters: method.parameters,
            result: method.result,
            isStatic: false,
            isInterface: true,
            isAbstract: false,
            isSpecial: special
        )
        target.isSuspend = method.isSuspend
        return target
    }

    func interfaceDefaultAccessBridges(_ plan: JVMClassPlan, methods: [JVMForeignMethod]) -> [JVMFunction] {
        let interfaceType = JVMValueType.reference(plan.name, nullable: false)
        return methods.map { method in
            var target = interfaceDefaultDispatchMethod(method, owner: plan.name, special: true)
            target.isSuspend = method.isSuspend
            return forwarder(
                owner: plan.name,
                name: interfaceDefaultBridgeName(method),
                parameters: [interfaceType] + method.parameters,
                result: method.result,
                access: 0x1009,
                target: target,
                receiver: .parameter(0),
                argumentOffset: 1,
                ownerIsInterface: true
            )
        }
    }

    func defaultImplsClass(for plan: JVMClassPlan, methods: [JVMForeignMethod]) -> JVMClass? {
        guard !methods.isEmpty else { return nil }
        let name = plan.name + "$DefaultImpls"
        let interfaceType = JVMValueType.reference(plan.name, nullable: false)
        let functions = methods.map { method -> JVMFunction in
            let parameters = [interfaceType] + method.parameters
            let accessName = interfaceDefaultBridgeName(method)
            let accessMethod = JVMForeignMethod(
                owner: plan.name,
                name: accessName,
                descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + method.result.descriptor,
                parameters: parameters,
                result: method.result,
                isStatic: true,
                isInterface: true,
                isAbstract: false,
                isSuspend: method.isSuspend
            )
            var function = forwarder(
                owner: name,
                name: method.name,
                parameters: parameters,
                result: method.result,
                access: 0x0009,
                target: accessMethod,
                receiver: .none,
                argumentOffset: 0
            )
            function.isSynthetic = false
            return function
        }
        var helper = JVMClass(name: name, superclass: "java/lang/Object", interfaces: [], access: 0x0031, functions: functions, properties: [])
        helper.outerName = plan.name
        helper.innerName = "DefaultImpls"
        helper.emitMetadata = false
        if let site = sema.symbols.symbol(plan.symbol)?.declSite {
            helper.sourceFileName = URL(fileURLWithPath: context.sourceManager.path(of: site.start.file)).lastPathComponent
        }
        return helper
    }

    func inheritedClassMethodSignatures(_ plan: JVMClassPlan, includeInterfaceDefaults: Bool = true, visited: Set<SymbolID> = []) -> Set<String> {
        guard !visited.contains(plan.symbol) else { return [] }
        let visited = visited.union([plan.symbol])
        var signatures = Set(plan.methods.filter { !$0.1.isSpecial }.map { jvmMemberKey($0.1) })
        for (_, _, property) in plan.properties {
            if !property.getter.isSpecial { signatures.insert(jvmMemberKey(property.getter)) }
            if let setter = property.setter, !setter.isSpecial { signatures.insert(jvmMemberKey(setter)) }
        }
        signatures.formUnion(plan.delegatedMethods.map { jvmMemberKey($0.1) })
        for (property, _, _) in plan.delegatedProperties {
            signatures.insert(jvmMemberKey(property.getter))
            if let setter = property.setter { signatures.insert(jvmMemberKey(setter)) }
        }
        if includeInterfaceDefaults {
            for parent in sourceInterfaceParents(of: plan.symbol) {
                signatures.formUnion(effectiveInterfaceMethods(parent).values.filter { !$0.isAbstract }.map(jvmMemberKey))
            }
        }
        for parent in sourceClassParents(of: plan.symbol) {
            signatures.formUnion(inheritedClassMethodSignatures(parent, visited: visited))
        }
        for parent in sema.symbols.directSupertypes(for: plan.symbol) where classes[parent] == nil && sema.symbols.symbol(parent)?.kind != .interface {
            guard let sourceName = try? className(parent),
                  let imported = context.jvmImports?.classes[JVMClasspathIndex.builtinName(sourceName) ?? sourceName] else { continue }
            signatures.formUnion(imported.methods.filter { !$0.isStatic && !$0.isConstructor && !$0.isSpecial }.map(jvmMemberKey))
        }
        return signatures
    }

    func interfaceDeclaration(for symbol: SymbolID) -> InterfaceDecl? {
        var stack = ast.files.flatMap(\.topLevelDecls)
        while let id = stack.popLast() {
            switch ast.arena.decl(id) {
            case let .interfaceDecl(decl):
                if sema.bindings.declSymbol(for: id) == symbol { return decl }
                stack.append(contentsOf: decl.nestedClasses + decl.nestedObjects)
                if let companion = decl.companionObject { stack.append(companion) }
                if let block = decl.companionBlockObject { stack.append(block) }
            case let .classDecl(decl):
                stack.append(contentsOf: decl.nestedClasses + decl.nestedObjects)
                if let companion = decl.companionObject { stack.append(companion) }
                if let block = decl.companionBlockObject { stack.append(block) }
            case let .objectDecl(decl):
                stack.append(contentsOf: decl.nestedClasses + decl.nestedObjects)
            default:
                break
            }
        }
        return nil
    }

    private func interfaceAncestors(of symbol: SymbolID) -> Set<SymbolID> {
        var visited: Set<SymbolID> = [symbol]
        var stack = [symbol]
        while let child = stack.popLast() {
            for parent in sema.symbols.directSupertypes(for: child)
                where sema.symbols.symbol(parent)?.kind == .interface && visited.insert(parent).inserted {
                stack.append(parent)
            }
        }
        visited.remove(symbol)
        return visited
    }

    func foreignInterfaceDefaultAccessorIsConcrete(_ accessor: JVMForeignMethod, owner: String) -> Bool {
        guard let imports = context.jvmImports,
              let info = imports.classes[owner],
              info.isInterface else { return true }
        if imports.kotlinMetadata(info) != nil { return true }
        guard let method = info.methods.first(where: {
            $0.name == accessor.name && $0.descriptor == accessor.descriptor
                && !$0.isStatic && !$0.isConstructor
        }) else { return true }
        return !method.isAbstract || imports.kotlinFunction(method)?.isAbstract == false
    }

    func foreignInterfaceDefaultMethods(for symbol: SymbolID, visited: Set<SymbolID> = []) -> [String: (method: JVMForeignMethod, owner: String)] {
        if let cached = foreignInterfaceDefaultMethodsCache[symbol] { return cached }
        var visited = visited
        guard visited.insert(symbol).inserted,
              classes[symbol] == nil,
              sema.symbols.symbol(symbol)?.kind == .interface,
              let declaration = interfaceDeclaration(for: symbol),
              let owner = try? className(symbol),
              JVMClasspathIndex.builtinName(owner).map({ $0 == owner }) ?? true else {
            foreignInterfaceDefaultMethodsCache[symbol] = [:]
            return [:]
        }
        var methods: [String: (method: JVMForeignMethod, owner: String)] = [:]
        for id in declaration.memberFunctions {
            guard case let .funDecl(function) = ast.arena.decl(id),
                  let functionSymbol = sema.bindings.declSymbol(for: id),
                  function.receiverType == nil,
                  !function.modifiers.contains(.private),
                  !function.modifiers.contains(.abstract),
                  function.body != .unit,
                  let reference = try? functionReference(function, symbol: functionSymbol, member: true) else { continue }
            var method = JVMForeignMethod(
                owner: owner,
                name: reference.name,
                descriptor: reference.descriptor,
                parameters: reference.parameters,
                result: reference.result,
                isStatic: false,
                isInterface: true,
                isAbstract: false
            )
            method.isSuspend = function.isSuspend
            methods[jvmMemberKey(method)] = (method, owner)
        }
        if !declaration.memberProperties.isEmpty {
            let propertyPlan = JVMClassPlan(symbol: symbol, name: owner, interface: declaration)
            if (try? prepareProperties(propertyPlan, ids: declaration.memberProperties)) != nil {
                for (_, _, property) in propertyPlan.properties {
                    let accessors = [property.getter] + (property.setter.map { [$0] } ?? [])
                    for accessor in accessors where !accessor.isAbstract && !accessor.isSpecial
                        && foreignInterfaceDefaultAccessorIsConcrete(accessor, owner: owner) {
                        methods[jvmMemberKey(accessor)] = (accessor, owner)
                    }
                }
            }
        }
        for parent in sema.symbols.directSupertypes(for: symbol) where classes[parent] == nil && sema.symbols.symbol(parent)?.kind == .interface {
            for (key, candidate) in foreignInterfaceDefaultMethods(for: parent, visited: visited).sorted(by: { $0.key < $1.key }) where methods[key] == nil {
                methods[key] = candidate
            }
        }
        foreignInterfaceDefaultMethodsCache[symbol] = methods
        return methods
    }

    private func legacyInterfaceDefault(for candidate: JVMInterfaceDefaultCandidate) -> JVMForeignMethod? {
        let interfaceType = JVMValueType.reference(candidate.owner, nullable: false)
        let parameters = [interfaceType] + candidate.method.parameters
        let descriptor = "(" + parameters.map(\.descriptor).joined() + ")" + candidate.method.result.descriptor
        return context.jvmImports?.classes[candidate.owner + "$DefaultImpls"]?.methods.first {
            $0.isStatic && $0.name == candidate.method.name && $0.descriptor == descriptor
        }
    }

    func interfaceDefaultForwarders(_ plan: JVMClassPlan, existing: [JVMFunction]) -> [JVMFunction] {
        guard !plan.isInterface else { return [] }
        let directInterfaces = sema.symbols.directSupertypes(for: plan.symbol)
            .filter { sema.symbols.symbol($0)?.kind == .interface }
            .sorted { $0.rawValue < $1.rawValue }
        guard !directInterfaces.isEmpty else { return [] }

        var ancestorsByInterface: [SymbolID: Set<SymbolID>] = [:]
        func strictAncestors(_ symbol: SymbolID) -> Set<SymbolID> {
            if let cached = ancestorsByInterface[symbol] { return cached }
            let ancestors = interfaceAncestors(of: symbol)
            ancestorsByInterface[symbol] = ancestors
            return ancestors
        }
        let roots = requireLeanResult(LeanParser.mostSpecificInterfaceDefaults(directInterfaces) { child, parent in
            strictAncestors(child).contains(parent)
        })
        let inheritedFromClass = inheritedClassMethodSignatures(plan, includeInterfaceDefaults: false)
        var existingPrivateByKey: [String: [Bool]] = [:]
        for function in existing {
            let key = function.reference.name + function.reference.descriptor
            existingPrivateByKey[key, default: []].append(function.isPrivate)
        }
        let interfaceSymbolByName = classes.reduce(into: [String: SymbolID]()) { result, entry in
            if entry.value.isInterface { result[entry.value.name] = entry.key }
        }

        var candidatesByKey: [String: [JVMInterfaceDefaultCandidate]] = [:]
        for symbol in roots {
            if let interface = classes[symbol] {
                for (key, method) in effectiveInterfaceMethods(interface) {
                    candidatesByKey[key, default: []].append(
                        JVMInterfaceDefaultCandidate(method: method, owner: interface.name, origin: symbol, isSource: true, isShadowed: false)
                    )
                }
                let declarations = Set(declaredInterfaceMethods(interface).map(jvmMemberKey))
                for parent in sema.symbols.directSupertypes(for: symbol) where classes[parent] == nil && sema.symbols.symbol(parent)?.kind == .interface {
                    for (key, candidate) in foreignInterfaceDefaultMethods(for: parent) {
                        candidatesByKey[key, default: []].append(
                            JVMInterfaceDefaultCandidate(method: candidate.method, owner: candidate.owner, origin: symbol, isSource: false, isShadowed: declarations.contains(key))
                        )
                    }
                }
            } else {
                for (key, candidate) in foreignInterfaceDefaultMethods(for: symbol) {
                    candidatesByKey[key, default: []].append(
                        JVMInterfaceDefaultCandidate(method: candidate.method, owner: candidate.owner, origin: symbol, isSource: false, isShadowed: false)
                    )
                }
            }
        }
        guard !candidatesByKey.isEmpty else { return [] }
        let keys = candidatesByKey.keys.sorted()
        let candidates = keys.map { key in
            candidatesByKey[key, default: []].map { candidate in
                (candidate: candidate, legacyDefault: candidate.isSource ? nil : legacyInterfaceDefault(for: candidate))
            }
        }
        let groups = keys.enumerated().map { index, key in
            LeanParser.InterfaceDefaultGroup(
                hasInheritedClassMethod: inheritedFromClass.contains(key),
                existingPrivate: existingPrivateByKey[key, default: []],
                candidates: candidates[index].map { candidate, legacy in
                    LeanParser.InterfaceDefaultCandidate(
                        origin: candidate.origin,
                        declaration: interfaceSymbolByName[candidate.method.owner],
                        isSource: candidate.isSource,
                        isAbstract: candidate.method.isAbstract,
                        isShadowed: candidate.isShadowed,
                        hasLegacyDefault: legacy != nil
                    )
                }
            )
        }
        let selections = requireLeanResult(LeanParser.interfaceDefaultForwarderSelections(groups, strictAncestors: strictAncestors))
        return selections.enumerated().compactMap { groupIndex, selection in
            guard let selection else { return nil }
            let (candidate, legacyDefault) = candidates[groupIndex][selection.index]
            let target: JVMForeignMethod
            let receiver: JVMForwardReceiver
            let includeInstanceInArguments: Bool
            switch selection.dispatch {
            case .source:
                target = interfaceDefaultDispatchMethod(candidate.method, owner: candidate.owner, special: true)
                receiver = .instance
                includeInstanceInArguments = false
            case .foreignSpecial:
                let owner = (try? className(candidate.origin)) ?? candidate.owner
                target = interfaceDefaultDispatchMethod(candidate.method, owner: owner, special: true)
                receiver = .none
                includeInstanceInArguments = true
            case .foreignLegacy:
                target = requireLeanResult(legacyDefault)
                receiver = .none
                includeInstanceInArguments = true
            }
            var function = forwarder(
                owner: plan.name,
                name: candidate.method.name,
                parameters: candidate.method.parameters,
                result: candidate.method.result,
                access: 0x0041,
                target: target,
                receiver: receiver,
                argumentOffset: 0,
                includeInstanceInArguments: includeInstanceInArguments
            )
            function.isSynthetic = false
            return function
        }
    }
}
