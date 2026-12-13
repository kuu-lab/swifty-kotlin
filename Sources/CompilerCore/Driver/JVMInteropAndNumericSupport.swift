import Foundation

enum JVMMetro: String {
    case createGraph
    case createGraphFactory

    static let package = "dev/zacsweers/metro/"
    static let sourcePackage = "dev.zacsweers.metro"
    static let annotationPrefix = "L" + package
    static let facade = package + "CreateGraphKt"
    static let graph = "L" + package + "DependencyGraph;"
    static let factory = "L" + package + "DependencyGraph$Factory;"
    static let provides = "L" + package + "Provides;"
    static let inject = "L" + package + "Inject;"
    static let singleIn = "L" + package + "SingleIn;"
    static let qualifier = "L" + package + "Qualifier;"
    static let contributesTo = "L" + package + "ContributesTo;"
    static let contributesBinding = "L" + package + "ContributesBinding;"
    static let contributesIntoSet = "L" + package + "ContributesIntoSet;"
    static let binds = "L" + package + "Binds;"
    static let intoSet = "L" + package + "IntoSet;"
    static let graphExtension = "L" + package + "GraphExtension;"
    static let extensionFactory = "L" + package + "GraphExtension$Factory;"
    static let contribution = "L" + package + "internal/MetroContribution;"
    static let origin = "L" + package + "Origin;"
    static let implementation = "L" + package + "internal/MetroImplMarker;"
    static let provider = "L" + package + "internal/CallableMetadata;"
    static let invoke = "L" + package + "internal/GraphFactoryInvokeFunctionMarker;"
    static let annotationDescriptors: Set<String> = [
        graph, factory, implementation, provider, invoke, provides, inject, singleIn, qualifier,
        contributesTo, contributesBinding, contributesIntoSet, binds, intoSet, graphExtension, extensionFactory,
        contribution, "L" + package + "BindingContainer;", origin,
    ]

    static let sourcePath = "<kswiftk-jvm-import>/metro-intrinsics.kt"
    static let source = """
    package dev.zacsweers.metro

    inline fun <reified T : Any> createGraph(): T = null!!
    inline fun <reified T : Any> createGraphFactory(): T = null!!
    """

    static func hidesFromSource(_ info: JVMClassInfo) -> Bool {
        info.annotations.contains { $0.descriptor == implementation || $0.descriptor == provider }
    }
}

extension JVMFunctionBuilder {
    func importedMetroCall(_ binding: CallBinding, id: ExprID) throws -> JVMIntrinsicResult? {
        guard let imports = context.jvmImports,
              let declarations = imports.metroDeclarationsFile,
              let symbol = program.sema.symbols.symbol(binding.chosenCallee),
              symbol.declSite?.start.file == declarations,
              let entry = JVMMetro(rawValue: context.interner.resolve(symbol.name))
        else { return nil }

        let missingArtifact = "Metro \(entry.rawValue) requires a concrete type and its Metro-generated JVM artifact on the classpath."
        guard let type = binding.substitutedTypeArguments.first.map({ program.specialized($0) }),
              case let .classType(nominal) = program.sema.types.kind(of: type) else {
            throw fail(missingArtifact, id)
        }
        let name = try program.className(nominal.classSymbol)
        let resultType = try program.expressionType(id)
        switch entry {
        case .createGraphFactory:
            guard let field = program.metroFactoryFields[nominal.classSymbol] ?? imports.metroFactoryInstance(name) else {
                throw fail(missingArtifact, id)
            }
            let instance = try value(field.type)
            instructions.append(.getStatic(field, instance))
            return JVMIntrinsicResult(value: try convert(instance, to: resultType))
        case .createGraph:
            guard let (field, method) = imports.metroGraphInvoker(name) else { throw fail(missingArtifact, id) }
            let companion = try value(field.type)
            instructions.append(.getStatic(field, companion))
            return JVMIntrinsicResult(value: try jdkCall(
                method.owner, method.name, [], method.result, receiver: companion, resolved: resultType
            ))
        }
    }
}

extension JVMMetroBindingEmitter {
    func extensionBinding(_ key: JVMMetroBindingKey) throws -> JVMMetroBinding? {
        guard key.qualifiers.isEmpty, key.type.hasPrefix("L"), key.type.hasSuffix(";"), !key.type.contains("<"),
              let imports = program.context.jvmImports else { return nil }
        let name = String(key.type.dropFirst().dropLast())
        if let child = imports.metroClassInfo(name), !child.annotations.metro(JVMMetro.graphExtension).isEmpty {
            return try makeExtension(child, inputs: [])
        }
        guard let factory = imports.metroClassInfo(name), !factory.annotations.metro(JVMMetro.extensionFactory).isEmpty,
              factory.annotations.metro(JVMMetro.contributesTo).contains(where: {
                  $0.metroClass("scope").map(scopes.contains) == true
              }),
              let method = factory.methods.first(where: { $0.isAbstract && !$0.isStatic && !$0.isConstructor }),
              let childName = method.result.referenceName, let child = imports.metroClassInfo(childName),
              !child.annotations.metro(JVMMetro.graphExtension).isEmpty else { return nil }
        try addExtensionFactory(factory, method: method, child: child)
        return JVMMetroBinding(recipe: .graph, type: .reference(factory.name, nullable: false), scope: nil)
    }

    private func makeExtension(_ child: JVMClassInfo, inputs: [(JVMMetroBindingKey, JVMValueType)]) throws -> JVMMetroBinding {
        let cacheKey = child.name + "|" + inputs.map { $0.0.description + ":" + $0.1.descriptor }.joined(separator: ",")
        if let cached = extensionGraphs[cacheKey] { return cached }
        let base = implementation + "$" + (child.name.split(separator: "/").last.map(String.init) ?? child.name) + "Impl"
        let ordinal = extensionNameCounts[base, default: 0]
        extensionNameCounts[base] = ordinal + 1
        let name = ordinal == 0 ? base : base + "_" + String(ordinal)
        let parentType = JVMValueType.reference(implementation, nullable: false)
        let parentField = JVMField(owner: name, name: "parentGraph", type: parentType, access: 0x0012)
        let fields = inputs.enumerated().map { index, input in
            JVMField(owner: name, name: "input" + String(index), type: input.1, access: 0x0012)
        }
        let annotation = child.annotations.metro(JVMMetro.graphExtension).first
        let scope = annotation?.metroClass("scope")
        let additional = annotation?.metroClasses("additionalScopes") ?? []
        let excluded = Set(annotation?.metroClasses("excludes") ?? [])
        var bindings = try program.metroBindings(scope: scope, additionalScopes: additional, excluded: excluded)
        for (input, field) in zip(inputs, fields) {
            bindings[input.0, default: []].append(JVMMetroBinding(recipe: .input(field), type: field.type, scope: nil))
        }
        try program.addMetroProviders(from: child, to: &bindings)
        let emitter = JVMMetroBindingEmitter(
            program: program, implementation: name, range: range,
            scopes: Set([scope].compactMap { $0 } + additional), bindings: bindings,
            parent: self, parentField: parentField, graphInterface: child.name
        )
        let entries = try program.metroGraphMethods(child.name, range: range).map { method in
            try emitter.entry(method, key: program.metroBindingKey(method.metroTypes.result, annotations: method.annotations))
        }
        let constructor = program.metroConstructor(name, fields: [parentField] + fields)
        let output = program.rawClass(name, interfaces: [child.name] + emitter.extensionInterfaces, access: 0x0030,
                                      functions: [constructor] + entries + emitter.methods,
                                      fields: [parentField] + fields + emitter.fields)
        classes += [output] + emitter.classes
        let binding = JVMMetroBinding(recipe: .extensionGraph(name),
                                      type: .reference(child.name, nullable: false), scope: nil)
        extensionGraphs[cacheKey] = binding
        return binding
    }

    private func addExtensionFactory(_ factory: JVMClassInfo, method: JVMForeignMethod, child: JVMClassInfo) throws {
        guard extensionFactories.insert(factory.name).inserted else { return }
        let inputs = try program.metroDependencies(method)
        let types = method.parameters
        let logicalTypes = types.enumerated().map { index, type in
            let parameters = method.kotlinFunction?.parameters ?? []
            return parameters.indices.contains(index) ? program.metroValueType(parameters[index].sourceType) ?? type : type
        }
        let logicalInputs = inputs.enumerated().map { index, key in
            JVMMetroBindingKey(logicalTypes[index] == types[index] ? key.type : logicalTypes[index].descriptor,
                               qualifiers: key.qualifiers)
        }
        let childBinding = try makeExtension(child, inputs: Array(zip(logicalInputs, logicalTypes)))
        guard case let .extensionGraph(name) = childBinding.recipe else { preconditionFailure() }
        let builder = try makeBuilder(method.name, result: method.result)
        let receiver = try builder.value(.reference(implementation, nullable: false))
        let arguments = try types.map { try builder.value($0) }
        let logicalArguments = try zip(arguments, logicalTypes).map { try builder.convert($0, to: $1) }
        let result = try builder.constructJDK(name, parameters: [receiver.type] + logicalTypes, arguments: [receiver] + logicalArguments)
        builder.instructions.append(.returnValue(result))
        let function = program.rawFunction(implementation, name: method.name, parameters: types, result: method.result,
                                           access: 0x0011, locals: builder.locals, instructions: builder.instructions)
        methods.append(function)
        let contribution = program.context.jvmImports?.metroAnnotatedClasses.first {
            $0.interfaces.contains(factory.name)
                && $0.annotations.metro(JVMMetro.contribution).contains {
                    $0.metroClass("scope").map(scopes.contains) == true
                }
        }
        extensionInterfaces.append(contribution?.name ?? factory.name)
    }
}

package enum JVMModifiedUTF8 {
    package enum Failure: Error, CustomStringConvertible {
        case lengthLimit
        case malformed(consumed: Int)
        case bridgeUnavailable

        package var description: String {
            switch self {
            case .lengthLimit: "A JVM string constant exceeds 65535 modified UTF-8 bytes."
            case let .malformed(consumed): "Malformed modified UTF-8 after consuming \(consumed) bytes."
            case .bridgeUnavailable: "Unable to run the bundled Lean Modified UTF-8 codec."
            }
        }
    }

    package static func encode(_ units: [UInt16]) throws -> [UInt8] {
        try LeanParser.encodeModifiedUTF8(units)
    }

    static func decode(_ bytes: UnsafeBufferPointer<UInt8>) throws -> [UInt16] {
        try LeanParser.decodeModifiedUTF8(bytes)
    }
}

/// Kotlin/JVM value-class mangling uses the first five bytes of MD5.
enum JVMNameHash {
    static func suffix(_ text: String) -> String {
        requireLeanResult(LeanParser.jvmNameHashSuffix(utf8Bytes: Array(text.utf8)))
    }

    static func javaStringHash(_ text: String) -> Int32 {
        var hash: Int32 = 0
        for unit in text.utf16 {
            hash = hash &* 31 &+ Int32(unit)
        }
        return hash
    }
}

struct JVMPlatformOperation: Decodable {
    let symbol: String
    let owner: String
    let name: String
    let descriptor: String
    let kind: String
}

extension JVMStdlibCatalog {
    static func platformOperations() throws -> [String: JVMPlatformOperation] {
        let operations = try JSONDecoder().decode([JVMPlatformOperation].self, from: read("platform-operations.json"))
        var result: [String: JVMPlatformOperation] = [:]
        for operation in operations {
            guard operation.symbol.hasPrefix("__jvm"), JVMProgramBuilder.isIdentifier(operation.symbol),
                  operation.owner.hasPrefix("java/"), ["static", "virtual", "interface", "constructor", "getStatic"].contains(operation.kind),
                  result.updateValue(operation, forKey: operation.symbol) == nil else { throw JVMFrontendError(message: "Invalid or duplicate JVM platform operation.") }
            _ = try JVMDescriptor.parse(operation.kind == "getStatic" ? "()" + operation.descriptor : operation.descriptor)
        }
        return result
    }
}

extension JVMFunctionBuilder {
    func platformOperation(_ operation: JVMPlatformOperation, arguments: [JVMValue], result: JVMValueType) throws -> JVMValue? {
        if operation.kind == "constructor" {
            let (parameters, _) = try JVMDescriptor.parse(operation.descriptor)
            guard arguments.count == parameters.count else { throw fail("Invalid JVM platform constructor arguments.") }
            let values = try zip(arguments, parameters).map { try convert($0.0, to: $0.1) }
            return try convert(constructJDK(operation.owner, parameters: parameters, arguments: values), to: result)
        }
        if operation.kind == "getStatic" {
            guard arguments.isEmpty else { throw fail("JVM static field access takes no arguments.") }
            let (_, type) = try JVMDescriptor.parse("()" + operation.descriptor)
            let field = JVMField(owner: operation.owner, name: operation.name, type: type, access: 0x19)
            let value = try value(type); instructions.append(.getStatic(field, value)); return try convert(value, to: result)
        }
        let (parameters, returns) = try JVMDescriptor.parse(operation.descriptor)
        let instance = operation.kind != "static"
        guard arguments.count == parameters.count + (instance ? 1 : 0) else { throw fail("Invalid JVM platform method arguments.") }
        let receiver = try instance ? convert(arguments[0], to: .reference(operation.owner, nullable: false)) : nil
        let values = Array(arguments.dropFirst(instance ? 1 : 0))
        return try jdkCall(operation.owner, operation.name, parameters, returns, receiver: receiver, arguments: values, interface: operation.kind == "interface", resolved: result)
    }
}

extension JVMProgramBuilder {
    func charSequenceInteropMethods(_ plan: JVMClassPlan, existing: [JVMFunction]) throws -> [JVMFunction] {
        guard !plan.methods.isEmpty || !plan.properties.isEmpty else { return [] }
        let methods = plan.methods.map(\.1)
        let properties = plan.properties.map { (name: $0.2.name, getter: $0.2.getter) }
        let forwarders = try JVMCharSequenceInteropPlan.forwarders(
            graph: charSequenceSupertypeGraph(root: plan.symbol),
            isInterface: plan.isInterface,
            methods: methods,
            properties: properties,
            existing: existing.map(\.reference)
        )

        func forward(_ target: JVMForeignMethod, as name: String) throws -> JVMFunction {
            let builder = try nominalBuilder(plan, name: name, parameters: target.parameters, result: target.result)
            let arguments = Array(builder.locals.dropFirst().prefix(target.parameters.count))
            let result = target.result == .unit ? nil : try builder.value(target.result)
            builder.instructions.append(.foreignCall(target, receiver: builder.thisValue!, arguments: arguments, result: result))
            builder.instructions.append(.returnValue(result))
            var function = builder.finish()
            function.access = 0x1001
            function.isSynthetic = true
            function.isMetadataHidden = true
            return function
        }

        return try forwarders.map { forwarder in
            let target = switch forwarder.bridge {
            case .charAt: methods[forwarder.targetIndex]
            case .length: properties[forwarder.targetIndex].getter
            }
            return try forward(target, as: forwarder.bridge.rawValue)
        }
    }

    private func charSequenceSupertypeGraph(root: SymbolID) -> [JVMCharSequenceInteropPlan.SupertypeNode] {
        var symbols = [root]
        var indices = [root: 0]
        var graph: [JVMCharSequenceInteropPlan.SupertypeNode] = []
        while graph.count < symbols.count {
            let symbol = symbols[graph.count]
            let parents = sema.symbols.directSupertypes(for: symbol).map { parent in
                if let index = indices[parent] { return index }
                let index = symbols.count
                indices[parent] = index
                symbols.append(parent)
                return index
            }
            graph.append(.init(isCharSequence: (try? className(symbol)) == "kotlin/CharSequence", parents: parents))
        }
        return graph
    }
}

extension JVMProgramBuilder {
    func isJvmStatic(_ symbol: SymbolID) -> Bool {
        sema.symbols.annotations(for: symbol).contains { annotation in
            annotation.annotationFQName == "kotlin.jvm.JvmStatic" || annotation.annotationFQName == "JvmStatic"
        }
    }

    func jvmStaticMethods(_ plan: JVMClassPlan) throws -> [JVMFunction] {
        guard let companion = classes.values.first(where: { $0.companionOwner == plan.symbol }) else { return [] }
        let candidates = companion.methods.map { declaration, target in
            let symbol = companion.methodSymbols[target.name + target.descriptor]
            return JVMStaticMemberBridgeCandidate(
                hasSymbol: symbol != nil,
                modifierBits: UInt64(UInt32(bitPattern: declaration.modifiers.rawValue)),
                isSuspend: target.isSuspend,
                resultIsUnit: target.result == .unit,
                annotations: symbol.map { sema.symbols.annotations(for: $0).map(\.annotationFQName) } ?? []
            )
        }
        let policies = requireLeanResult(LeanParser.jvmStaticMemberBridgePolicies(
            ownerIsInterface: plan.isInterface,
            candidates: candidates
        ))
        return try zip(companion.methods, policies).compactMap { entry, policy in
            let (declaration, target) = entry
            guard policy.generatesBridge else { return nil }
            guard companion.methodSymbols[target.name + target.descriptor] != nil else {
                throw JVMFrontendError(message: "Missing JVM @JvmStatic companion method symbol.", range: declaration.range)
            }
            let builder = try nominalBuilder(plan, name: target.name, parameters: target.parameters,
                                             result: target.result, staticBody: true)
            builder.isSuspendBody = policy.isSuspend
            let parameters = Array(builder.locals)
            let receiver = try builder.value(.reference(companion.name, nullable: false))
            builder.instructions.append(.getStatic(singletonField(companion), receiver))
            let returned = policy.resultIsUnit ? nil : try builder.value(target.result)
            builder.instructions.append(.foreignCall(target, receiver: receiver, arguments: parameters, result: returned))
            builder.instructions.append(.returnValue(returned))
            var result = builder.finish()
            result.isSuspend = policy.isSuspend
            result.access = policy.access
            result.isSynthetic = policy.isSynthetic
            result.isMetadataHidden = policy.isMetadataHidden
            result.isJvmSynthetic = policy.isJvmSynthetic
            result.checksParameters = policy.checksParameters
            return result
        }
    }
}

extension JVMFunctionBuilder {
    func numericFloorDiv(_ receiver: ExprID, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard args.count == 1, !args[0].isSpread,
              args[0].label.map({ context.interner.resolve($0) }) == nil
                || args[0].label.map({ context.interner.resolve($0) }) == "other",
              let rawType = evaluatedOperands[receiver]?.type ?? (try? program.expressionType(receiver)),
              let sourceType = rawType.numericCarrier,
              let argumentType = (try? program.expressionType(args[0].expr))?.numericCarrier
        else { return nil }
        let signed: Set<JVMValueType> = [.byte, .short, .int, .long]
        guard signed.contains(sourceType), signed.contains(argumentType) else { return nil }

        if let selected = program.sema.bindings.callBinding(for: id)?.chosenCallee
            ?? program.sema.bindings.identifierSymbol(for: id)
        {
            guard let symbol = program.sema.symbols.symbol(selected) else { return nil }
            let primitiveName: String? = switch sourceType {
            case .byte: "Byte"
            case .short: "Short"
            case .int: "Int"
            case .long: "Long"
            default: nil
            }
            let knownNames = KnownCompilerNames(interner: context.interner)
            let fqName = symbol.fqName
            let isBuiltin = (fqName.count == 2 && fqName[0] == knownNames.kotlin
                && fqName[1] == knownNames.floorDiv)
                || (fqName.count == 3 && fqName[0] == knownNames.kotlin
                    && fqName[2] == knownNames.floorDiv
                    && primitiveName.map { fqName[1] == context.interner.intern($0) } == true)
            guard isBuiltin,
                  symbol.declSite.map({ context.sourceManager.origin(of: $0.start.file) != .user }) ?? true
            else { return nil }
        }

        let type = try numericType(sourceType, argumentType)
        let left = try convert(requireValue(receiver), to: type)
        let right = try convert(requireValue(args[0].expr), to: type)
        return JVMIntrinsicResult(value: try jdkCall(
            "java/lang/Math", "floorDiv", [type, type], type, arguments: [left, right]
        ))
    }
}

extension JVMFunctionBuilder {
    func numericMod(
        _ receiver: ExprID,
        sourceType: JVMValueType,
        args: [CallArgument],
        id: ExprID
    ) throws -> JVMValue? {
        if let selected = program.sema.bindings.callBinding(for: id)?.chosenCallee
            ?? program.sema.bindings.identifierSymbol(for: id)
        {
            guard let symbol = program.sema.symbols.symbol(selected) else { return nil }
            let primitiveName: String? = switch sourceType {
            case .byte: "Byte"
            case .short: "Short"
            case .int: "Int"
            case .long: "Long"
            case .float: "Float"
            case .double: "Double"
            default: nil
            }
            let knownNames = KnownCompilerNames(interner: context.interner)
            let fqName = symbol.fqName
            let isBuiltin = (fqName.count == 2 && fqName[0] == knownNames.kotlin
                && fqName[1] == knownNames.mod)
                || (fqName.count == 3 && fqName[0] == knownNames.kotlin
                    && fqName[2] == knownNames.mod
                    && primitiveName.map { fqName[1] == context.interner.intern($0) } == true)
            guard isBuiltin,
                  symbol.declSite.map({ context.sourceManager.origin(of: $0.start.file) != .user }) ?? true
            else { return nil }
        }
        guard args.count == 1, args[0].label == nil, !args[0].isSpread,
              let argumentType = (try? program.expressionType(args[0].expr))?.numericCarrier
        else { return nil }
        let signed: Set<JVMValueType> = [.byte, .short, .int, .long]
        let floating: Set<JVMValueType> = [.float, .double]
        guard (signed.contains(sourceType) && signed.contains(argumentType))
            || (floating.contains(sourceType) && floating.contains(argumentType))
        else { return nil }

        let resultType: JVMValueType
        if case .safeMemberCall = arena.expr(id), let semantic = program.sema.bindings.exprType(for: id) {
            resultType = try program.type(program.sema.types.makeNonNullable(semantic))
        } else {
            resultType = try program.expressionType(id)
        }
        let calculationType = try numericType(sourceType, argumentType)
        let left = try convert(requireValue(receiver), to: calculationType)
        let right = try convert(requireValue(args[0].expr), to: calculationType)
        if signed.contains(sourceType) {
            let value = try jdkCall(
                "java/lang/Math", "floorMod", [calculationType, calculationType], calculationType,
                arguments: [left, right]
            )!
            return try convert(value, to: resultType)
        }

        let remainder = try value(calculationType)
        instructions.append(.binary(.modulo, left, right, remainder))
        let zero = try constant(calculationType == .float ? .float(0) : .double(0), calculationType)
        let isZero = try value(.boolean)
        instructions.append(.binary(.equal, remainder, zero, isZero))
        let checkSign = label(), adjust = label(), end = label()
        let result = try value(calculationType)
        instructions.append(.jumpIfFalse(isZero, checkSign))
        instructions.append(.copy(remainder, result))
        jump(end)
        mark(checkSign)
        let remainderSign = try jdkCall("java/lang/Math", "signum", [calculationType], calculationType, arguments: [remainder])!
        let divisorSign = try jdkCall("java/lang/Math", "signum", [calculationType], calculationType, arguments: [right])!
        let sameSign = try value(.boolean)
        instructions.append(.binary(.equal, remainderSign, divisorSign, sameSign))
        instructions.append(.jumpIfFalse(sameSign, adjust))
        instructions.append(.copy(remainder, result))
        jump(end)
        mark(adjust)
        instructions.append(.binary(.add, remainder, right, result))
        mark(end)
        return try convert(result, to: resultType)
    }
}
