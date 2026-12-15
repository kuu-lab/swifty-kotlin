import Foundation

extension JVMProgramBuilder {
    func enumField(_ plan: JVMClassPlan, name: String) -> JVMField {
        JVMField(owner: plan.name, name: name, type: .reference(plan.name, nullable: false), access: 0x4019)
    }
    func enumValuesField(_ plan: JVMClassPlan) -> JVMField {
        JVMField(owner: plan.name, name: "$VALUES", type: .reference("[L" + plan.name + ";", nullable: false), access: 0x101A)
    }
    func enumEntriesField(_ plan: JVMClassPlan) -> JVMField {
        JVMField(owner: plan.name, name: "$ENTRIES", type: .reference("kotlin/enums/EnumEntries", nullable: false), access: 0x101A)
    }
    func decorateEnum(_ plan: JVMClassPlan, result: inout JVMClass) throws {
        let entries = plan.declaration!.enumEntries
        let ownerName = sema.symbols.symbol(plan.symbol)!.fqName
        result.enumEntries = entries.map { context.interner.resolve($0.name) }
        let fields = try entries.map { entry -> JVMField in
            var field = enumField(plan, name: context.interner.resolve(entry.name))
            guard let symbol = sema.symbols.lookupAll(fqName: ownerName + [entry.name]).first(where: {
                sema.symbols.symbol($0)?.kind == .field
            }) else { throw JVMFrontendError(message: "Missing JVM enum entry symbol.", range: entry.range) }
            field.annotations = try annotations(for: symbol, target: nil)
            return field
        }
        result.extraFields += fields + [enumValuesField(plan), enumEntriesField(plan)]
    }

    private func enumEntryInitialization(
        _ entry: EnumEntryDecl, in plan: JVMClassPlan
    ) throws -> (owner: String, parameterTypes: [JVMValueType], parameters: [ValueParamDecl], binding: CallBinding?) {
        let ownerName = sema.symbols.symbol(plan.symbol)!.fqName
        let entrySymbol = sema.symbols.lookupAll(fqName: ownerName + [entry.name]).first {
            sema.symbols.symbol($0)?.kind == .field
        }
        let body = entrySymbol.flatMap { classes[$0] }
        let binding = entrySymbol.flatMap { sema.bindings.enumEntryConstructorBinding(for: $0) }
        guard let initialization = LeanParser.planJVMEnumEntry(
            owner: plan.symbol, name: entry.name, bodyOwner: body?.enumParent, bodyName: body?.enumEntry?.name,
            bound: binding?.chosenCallee, primary: plan.constructors.first { $0.2 }?.0,
            declared: plan.constructors.map(\.0)
        ), let constructor = methods[initialization.constructor],
           let parameters = sourceParameters[initialization.constructor] else {
            throw JVMFrontendError(message: "Missing JVM enum entry constructor.", range: entry.range)
        }
        let owner = (initialization.usesEntryClass ? body : nil)?.name ?? plan.name
        return (owner, constructor.parameters, parameters, binding)
    }

    func enumMethods(_ plan: JVMClassPlan) throws -> [JVMFunction] {
        let type = JVMValueType.reference(plan.name, nullable: false), arrayType = enumValuesField(plan).type
        let b = try nominalBuilder(plan, name: "<clinit>", staticBody: true)
        let entries = plan.declaration!.enumEntries
        var values: [JVMValue] = []
        for (ordinal, entry) in entries.enumerated() {
            let name = context.interner.resolve(entry.name)
            let initialization = try enumEntryInitialization(entry, in: plan)
            let allocated = try b.value(.reference(initialization.owner, nullable: false))
            b.instructions.append(.allocate(initialization.owner, allocated))
            var args = [try b.constant(.string(name), .string), try b.constant(.int(Int32(ordinal)), .int)]
            let ordered = try b.arguments(
                entry.constructorArgs, binding: initialization.binding, parameters: initialization.parameterTypes,
                declarations: initialization.parameters
            )
            args += ordered.values
            if LeanParser.needsJVMEnumEntryDefaultArguments(ordered.masks) {
                args += try b.maskArguments(ordered.masks, constructor: true)
            }
            let params = args.map(\.type)
            let ctor = JVMForeignMethod(owner: initialization.owner, name: "<init>", descriptor: "(" + params.map(\.descriptor).joined() + ")V", parameters: params, result: allocated.type, isStatic: false, isInterface: false, isAbstract: false)
            b.instructions += [.foreignCall(ctor, receiver: allocated, arguments: args, result: nil), .putStatic(enumField(plan, name: name), allocated)]
            values.append(allocated)
        }
        let array = try b.value(arrayType), count = try b.constant(.int(Int32(values.count)), .int)
        b.instructions.append(.newArray(type, count: count, result: array))
        for (i, value) in values.enumerated() { b.instructions.append(.arraySet(array, try b.constant(.int(Int32(i)), .int), value)) }
        b.instructions.append(.putStatic(enumValuesField(plan), array))
        let list = try b.constructJDK(facadeName + "$EnumEntries", parameters: [.reference("[Ljava/lang/Enum;", nullable: false)], arguments: [array])
        b.instructions += [.putStatic(enumEntriesField(plan), list), .returnValue(nil)]
        var initializer = b.finish(); initializer.access = 8

        let v = try nominalBuilder(plan, name: "values", result: arrayType, staticBody: true)
        let source = try v.value(arrayType); v.instructions.append(.getStatic(enumValuesField(plan), source))
        let clone = JVMForeignMethod(owner: arrayType.referenceName!, name: "clone", descriptor: "()Ljava/lang/Object;", parameters: [], result: .reference("java/lang/Object", nullable: true), isStatic: false, isInterface: false, isAbstract: false)
        let result = try v.value(arrayType)
        v.instructions += [.foreignCall(clone, receiver: source, arguments: [], result: result), .returnValue(result)]
        var valuesMethod = v.finish(); valuesMethod.access = 0x0009

        let n = try nominalBuilder(plan, name: "valueOf", parameters: [.string], result: type, staticBody: true)
        // Enum.valueOf needs the actual Class object; Class.forName also works
        // for library consumers using a separate application class loader.
        let cls = try n.jdkCall("java/lang/Class", "forName", [.string], .reference("java/lang/Class", nullable: false), arguments: [n.constant(.string(plan.name.replacingOccurrences(of: "/", with: ".")), .string)])!
        let value = try n.jdkCall("java/lang/Enum", "valueOf", [cls.type, .string], .reference("java/lang/Enum", nullable: false), arguments: [cls, n.locals[0]], resolved: type)!
        n.instructions.append(.returnValue(value))
        var valueOf = n.finish(); valueOf.access = 9
        valueOf.javaParameters = [JVMMethodParameter("value")]

        let e = try nominalBuilder(plan, name: "getEntries", result: enumEntriesField(plan).type, staticBody: true)
        let all = try e.value(enumEntriesField(plan).type)
        e.instructions += [.getStatic(enumEntriesField(plan), all), .returnValue(all)]
        var getEntries = e.finish(); getEntries.access = 9
        getEntries.genericSignature = "()Lkotlin/enums/EnumEntries<L" + plan.name + ";>;"

        var functions = [initializer, valuesMethod, valueOf, getEntries]
        if let serializer = try enumSerializerMethod(plan) {
            functions.append(serializer)
        }
        return functions
    }

    private func enumSerializerMethod(_ plan: JVMClassPlan) throws -> JVMFunction? {
        guard let serializerSymbol = sema.serializationClasses[plan.symbol]?.companionSerializerMethod,
              let serializerInfo = sema.symbols.symbol(serializerSymbol),
              serializerInfo.flags.contains(.static),
              sema.symbols.parentSymbol(for: serializerSymbol) == plan.symbol,
              let signature = sema.symbols.functionSignature(for: serializerSymbol)
        else { return nil }

        let serializerType = try functionReturnType(signature.returnType)
        let factoryFQName = ["kotlinx", "serialization", "internal", "createSimpleEnumSerializer"].map(context.interner.intern)
        let factorySymbol = sema.symbols.lookupAll(fqName: factoryFQName).first {
            sema.symbols.symbol($0)?.kind == .function
        }
        let factory: JVMForeignMethod
        if let factorySymbol, let reference = references[factorySymbol], let owner = reference.owner {
            factory = JVMForeignMethod(
                owner: owner,
                name: reference.name,
                descriptor: reference.descriptor,
                parameters: reference.parameters,
                result: reference.result,
                isStatic: true,
                isInterface: false,
                isAbstract: false
            )
        } else if let factorySymbol, let imported = context.jvmImports?.method(for: factorySymbol) ?? methods[factorySymbol] {
            factory = imported
        } else {
            let enumArray = JVMValueType.reference("[Ljava/lang/Enum;", nullable: false)
            factory = JVMForeignMethod(
                owner: "kotlinx/serialization/internal/EnumsKt",
                name: "createSimpleEnumSerializer",
                descriptor: "(Ljava/lang/String;[Ljava/lang/Enum;)Lkotlinx/serialization/KSerializer;",
                parameters: [.string, enumArray],
                result: serializerType,
                isStatic: true,
                isInterface: false,
                isAbstract: false
            )
        }

        let builder = try nominalBuilder(plan, name: "serializer", result: serializerType, staticBody: true)
        let values = try builder.jdkCall(plan.name, "values", [], enumValuesField(plan).type, arguments: [])
        guard let values else { throw JVMFrontendError(message: "Missing JVM enum values method.", range: plan.declaration?.range) }
        let serialName = sema.symbols.symbol(plan.symbol)!.fqName.map(context.interner.resolve).joined(separator: ".")
        let nameValue = try builder.constant(.string(serialName), .string)
        let result = try builder.value(serializerType)
        let arguments = [
            try builder.convert(nameValue, to: factory.parameters[0]),
            try builder.convert(values, to: factory.parameters[1]),
        ]
        builder.instructions.append(.foreignCall(factory, receiver: nil, arguments: arguments, result: result))
        builder.instructions.append(.returnValue(result))
        var function = builder.finish()
        function.access = 0x0009
        function.genericSignature = "()Lkotlinx/serialization/KSerializer<L" + plan.name + ";>;"
        return function
    }

    func emitEnumEntryConstructors(_ plan: JVMClassPlan) throws -> [JVMFunction] {
        let parent = classes[plan.enumParent!]!
        let initialization = try enumEntryInitialization(plan.enumEntry!, in: parent)
        let params: [JVMValueType] = [.string, .int] + initialization.parameterTypes
        let declarations = initialization.parameters
        let direct = try emitEnumEntryConstructor(plan, parent: parent, parameters: params, access: 0)
        guard declarations.contains(where: \.hasDefaultValue) else { return [direct] }
        let masks = LeanDefaultMaskLayoutPlanner.wordCount(paramCount: declarations.count)
        let marker = JVMValueType.reference("kotlin/jvm/internal/DefaultConstructorMarker", nullable: true)
        let defaults = try emitEnumEntryConstructor(
            plan, parent: parent, parameters: params + Array(repeating: .int, count: masks) + [marker], access: 0x1000
        )
        return [direct, defaults]
    }

    private func emitEnumEntryConstructor(
        _ plan: JVMClassPlan, parent: JVMClassPlan, parameters params: [JVMValueType], access: UInt16
    ) throws -> JVMFunction {
        let b = try nominalBuilder(plan, name: "<init>", parameters: params)
        let arguments = Array(b.locals.dropFirst())
        let ctor = JVMForeignMethod(owner: parent.name, name: "<init>", descriptor: "(" + params.map(\.descriptor).joined() + ")V", parameters: params, result: .reference(parent.name, nullable: false), isStatic: false, isInterface: false, isAbstract: false)
        b.instructions.append(.foreignCall(ctor, receiver: b.thisValue, arguments: arguments, result: nil))
        b.scopes = [[:]]
        try emitInitializers(plan, builder: b, object: b.thisValue!)
        if !b.terminated { b.instructions.append(.returnValue(nil)) }
        var f = b.finish(constructor: true); f.access = access; return f
    }

    func enumRuntime() -> [JVMClass] {
        guard classes.values.contains(where: \.isEnum) else { return [] }
        let marker = rawClass("kotlin/jvm/internal/markers/KMappedMarker", access: 0x0601, isRuntimeFallback: true)
        var entries = rawClass("kotlin/enums/EnumEntries", interfaces: ["java/util/List", marker.name], access: 0x0601, isRuntimeFallback: true)
        entries.genericSignature = "<E:Ljava/lang/Enum<TE;>;>Ljava/lang/Object;Ljava/util/List<TE;>;Lkotlin/jvm/internal/markers/KMappedMarker;"
        let name = facadeName + "$EnumEntries", array: JVMValueType = .reference("[Ljava/lang/Enum;", nullable: false)
        let own = JVMValue(slot: 0, type: .reference(name, nullable: false)), input = JVMValue(slot: 1, type: array)
        let field = JVMField(owner: name, name: "values", type: array, access: 0x12)
        let parent = JVMForeignMethod(owner: "java/util/AbstractList", name: "<init>", descriptor: "()V", parameters: [], result: .reference("java/util/AbstractList", nullable: false), isStatic: false, isInterface: false, isAbstract: false)
        let ctor = rawFunction(name, name: "<init>", parameters: [array], result: .unit, access: 1, locals: [own, input], instructions: [.foreignCall(parent, receiver: own, arguments: [], result: nil), .putField(field, own, input), .returnValue(nil)], constructor: true)
        let size = JVMValue(slot: 2, type: .int)
        let sizeMethod = rawFunction(name, name: "size", parameters: [], result: .int, access: 0x11, locals: [own, input, size], instructions: [.getField(field, own, input), .arrayLength(input, size), .returnValue(size)])
        let index = JVMValue(slot: 1, type: .int), data = JVMValue(slot: 2, type: array), result = JVMValue(slot: 3, type: .reference("java/lang/Object", nullable: true))
        let get = rawFunction(name, name: "get", parameters: [.int], result: result.type, access: 0x11, locals: [own, index, data, result], instructions: [.getField(field, own, data), .arrayGet(data, index, result), .returnValue(result)])
        let type = JVMClass(name: name, superclass: parent.owner, interfaces: [entries.name], access: 0x1031, functions: [ctor, sizeMethod, get], properties: [])
        var implementation = type; implementation.emitMetadata = false; implementation.extraFields = [field]
        return [marker, entries].filter { candidate in
            !classes.values.contains(where: { $0.name == candidate.name }) && context.jvmImports?.classes[candidate.name] == nil
        } + [implementation]
    }
}
