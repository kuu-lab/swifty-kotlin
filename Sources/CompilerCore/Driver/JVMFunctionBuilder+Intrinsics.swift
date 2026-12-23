import Foundation

struct JVMIntrinsicResult { let value: JVMValue? }

extension JVMProgramBuilder {
    func builtinMethod(_ symbolID: SymbolID) -> JVMForeignMethod? {
        if let symbol = sema.symbols.symbol(symbolID),
           symbol.fqName == KnownCompilerNames(interner: context.interner).javaLangSystemCompanionArraycopyFQName,
           symbol.declSite.map({ context.sourceManager.origin(of: $0.start.file) != .user }) == true {
            let object: JVMValueType = .reference("java/lang/Object", nullable: true)
            return JVMForeignMethod(owner: "java/lang/System", name: "arraycopy", descriptor: "(Ljava/lang/Object;ILjava/lang/Object;II)V", parameters: [object, .int, object, .int, .int], result: .unit, isStatic: true, isInterface: false, isAbstract: false)
        }
        // The Kotlin declaration models the concrete containsAll inherited from
        // AbstractCollection (or java.util.AbstractCollection in our runtime).
        // Preserve normal virtual dispatch when called on a concrete subclass.
        if let symbol = sema.symbols.symbol(symbolID), symbol.kind == .function,
           symbol.fqName.map(context.interner.resolve) == ["kotlin", "collections", "AbstractSet", "containsAll"],
           symbol.declSite.map({ context.sourceManager.origin(of: $0.start.file) != .user }) == true {
            let collection: JVMValueType = .reference("java/util/Collection", nullable: false)
            return JVMForeignMethod(owner: "kotlin/collections/AbstractSet", name: "containsAll", descriptor: "(Ljava/util/Collection;)Z", parameters: [collection], result: .boolean, isStatic: false, isInterface: false, isAbstract: false)
        }
        // `Any()` maps here rather than in builtinName: supertype planning
        // relies on builtinName leaving kotlin/Any unmapped to skip it.
        guard let symbol = sema.symbols.symbol(symbolID), symbol.kind == .constructor,
              let parent = sema.symbols.parentSymbol(for: symbolID), classes[parent] == nil,
              let source = try? className(parent), let name = source == "kotlin/Any" ? "java/lang/Object" : JVMClasspathIndex.builtinName(source),
              (name.hasPrefix("java/lang/") || ["java/util/NoSuchElementException", "java/util/AbstractCollection", "java/util/AbstractList", "java/util/AbstractSet", "java/util/AbstractMap", "java/util/ArrayList", "kotlin/collections/AbstractList", "kotlin/collections/AbstractSet", "kotlin/collections/IntIterator", "kotlin/collections/CharIterator", "kotlin/NotImplementedError", "kotlin/TypeCastException", "kotlin/UninitializedPropertyAccessException"].contains(name)), let signature = sema.symbols.functionSignature(for: symbolID),
              let parameters = try? signature.parameterTypes.map(type) else { return nil }
        return JVMForeignMethod(owner: name, name: "<init>", descriptor: "(" + parameters.map(\.descriptor).joined() + ")V", parameters: parameters, result: .reference(name, nullable: false), isStatic: false, isInterface: false, isAbstract: false)
    }
}

extension JVMFunctionBuilder {
    func isStdlibLazyGetValue(_ symbol: SymbolID) -> Bool {
        let symbols = program.sema.symbols
        guard let declaration = symbols.symbol(symbol),
              declaration.fqName.map(context.interner.resolve) == ["kotlin", "getValue"],
              declaration.declSite.map({ context.sourceManager.origin(of: $0.start.file) != .user }) ?? true,
              let signature = symbols.functionSignature(for: symbol),
              let receiver = signature.receiverType,
              case let .classType(type) = program.sema.types.kind(of: receiver),
              let receiverSymbol = symbols.symbol(type.classSymbol)
        else { return false }
        return receiverSymbol.fqName.map(context.interner.resolve) == ["kotlin", "Lazy"]
    }

    func isImplicitLazyGetValue(_ symbol: SymbolID, id: ExprID, argumentCount: Int) -> Bool {
        guard let declaration = program.sema.symbols.symbol(symbol),
              declaration.fqName.map(context.interner.resolve) == ["kotlin", "collections", "getValue"],
              argumentCount == 2,
              let signature = program.sema.symbols.functionSignature(for: symbol),
              signature.parameterTypes.count == argumentCount,
              let receiverType = signature.receiverType,
              case let .classType(receiverClass) = program.sema.types.kind(of: receiverType),
              program.sema.symbols.symbol(receiverClass.classSymbol)?.fqName.map(context.interner.resolve) == ["kotlin", "Lazy"],
              let receiver = implicitExtensionReceiver(id) else { return false }
        return isMemberReceiver(receiver, owner: "kotlin/Lazy")
    }

    func jdkCall(_ owner: String, _ name: String, _ parameters: [JVMValueType], _ resultType: JVMValueType, receiver: JVMValue? = nil, arguments: [JVMValue] = [], interface: Bool = false, special: Bool = false, resolved: JVMValueType? = nil) throws -> JVMValue? {
        var args: [JVMValue] = []
        for (arg, type) in zip(arguments, parameters) { args.append(try convert(arg, to: type)) }
        let method = JVMForeignMethod(owner: owner, name: name, descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + resultType.descriptor, parameters: parameters, result: resultType, isStatic: receiver == nil, isInterface: interface, isAbstract: false, isSpecial: special)
        let resolvedType = resolved ?? resultType
        let logical = resultType.referenceName != nil ? resolvedType.withBoxedUnit : resolvedType
        let result = resultType == .unit ? nil : try value(foreignResultType(resultType, resolved: logical))
        instructions.append(.foreignCall(method, receiver: receiver, arguments: args, result: result))
        return try result.map { try convert($0, to: logical) }
    }
    func constructJDK(_ name: String, parameters: [JVMValueType] = [], arguments: [JVMValue] = []) throws -> JVMValue {
        let object = try value(.reference(name, nullable: false))
        instructions.append(.allocate(name, object))
        let method = JVMForeignMethod(owner: name, name: "<init>", descriptor: "(" + parameters.map(\.descriptor).joined() + ")V", parameters: parameters, result: object.type, isStatic: false, isInterface: false, isAbstract: false)
        instructions.append(.foreignCall(method, receiver: object, arguments: arguments, result: nil))
        return object
    }
    func intrinsicCall(_ symbolID: SymbolID, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        if let method = program.builtinMethod(symbolID) {
            let receiver = try method.isConstructor || method.isStatic ? nil : instance(id)
            return JVMIntrinsicResult(value: try foreign(method, receiver: receiver, args: args, id: id))
        }
        guard let symbol = program.sema.symbols.symbol(symbolID), symbol.declSite.map({ context.sourceManager.origin(of: $0.start.file) != .user }) ?? true else { return nil }
        if let result = try resultCompanionCall(symbolID, args: args, id: id) { return result }
        if let result = try stringCompanionFormatCall(symbolID, receiver: nil, args: args, id: id) { return result }
        if let delegate = try delegationIntrinsic(symbol, args: args, id: id) { return delegate }
        if let coroutine = try coroutineCall(symbol, args: args, id: id) { return coroutine }
        let fq = symbol.fqName.map(context.interner.resolve).joined(separator: "/")
        let name = context.interner.resolve(symbol.name)
        let resultType = try program.expressionType(id)
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        if fq == "kotlin/__kk_assertions_enabled", args.isEmpty {
            if let forcedState = context.options.assertionsMode.forcedState {
                return JVMIntrinsicResult(value: try constant(.boolean(forcedState), resultType))
            }
            guard let owner = reference.owner else { throw fail("Missing JVM assertion caller class.", id) }
            let klass = try value(.reference("java/lang/Class", nullable: false))
            instructions.append(.classLiteral(owner, klass))
            return JVMIntrinsicResult(value: try jdkCall(
                "java/lang/Class", "desiredAssertionStatus", [], .boolean,
                receiver: klass, resolved: resultType
            ))
        }
        if symbol.kind == .constructor, args.count == 1, args.allSatisfy({ $0.label == nil && !$0.isSpread }),
           let parent = program.sema.symbols.parentSymbol(for: symbolID),
           (try? program.className(parent)) == "java/util/concurrent/atomic/AtomicReference" {
            let value = try convert(requireValue(args[0].expr), to: object)
            return JVMIntrinsicResult(value: try convert(constructJDK("java/util/concurrent/atomic/AtomicReference", parameters: [object], arguments: [value]), to: resultType))
        }
        if fq == "kotlin/io/path/Path", name == "Path", args.count >= 1, args.allSatisfy({ !$0.isSpread }) {
            let path = try convert(requireValue(args[0].expr), to: .string)
            let more = Array(args.dropFirst())
            let strings = try value(.reference("[Ljava/lang/String;", nullable: false))
            instructions.append(.newArray(.string, count: try constant(.int(Int32(more.count)), .int), result: strings))
            for (index, arg) in more.enumerated() {
                instructions.append(.arraySet(strings, try constant(.int(Int32(index)), .int), try convert(requireValue(arg.expr), to: .string)))
            }
            return JVMIntrinsicResult(value: try jdkCall("java/nio/file/Paths", "get", [.string, .reference("[Ljava/lang/String;", nullable: false)], .reference("java/nio/file/Path", nullable: false), arguments: [path, strings], resolved: resultType))
        }
        if ["kotlin/jvm/internal/__jvmMonitorEnter", "kotlin/jvm/internal/__jvmMonitorExit"].contains(fq),
           args.count == 1,
           symbol.declSite.map({
               context.sourceManager.origin(of: $0.start.file)?.isBundledStdlib == true
           }) == true {
            instructions.append(.monitor(try requireValue(args[0].expr), enter: name == "__jvmMonitorEnter"))
            return JVMIntrinsicResult(value: nil)
        }
        if context.options.stdlibOnly, fq.hasPrefix("kotlin/jvm/internal/__jvm") {
            let values = try args.map { try requireValue($0.expr) }
            if name == "__jvmReinterpret", values.count == 1 {
                guard values[0].type.descriptor == resultType.descriptor else {
                    throw fail("JVM reinterpret requires matching physical types.", id)
                }
                return JVMIntrinsicResult(value: try convert(values[0], to: resultType))
            }
            if name == "__jvmEnumEntries", values.count == 1 {
                let array: JVMValueType = .reference("[Ljava/lang/Enum;", nullable: false)
                return JVMIntrinsicResult(value: try convert(constructJDK(program.coroutineIntrinsicOwner + "$EnumEntries", parameters: [array], arguments: [convert(values[0], to: array)]), to: resultType))
            }
            if name == "__jvmResultValue", let first = values.first {
                return JVMIntrinsicResult(value: try jdkCall("kotlin/Result", "unbox-impl", [], object, receiver: first))
            }
            if name == "__jvmResume", values.count == 2 { return JVMIntrinsicResult(value: try jdkCall("kotlin/coroutines/Continuation", "resumeWith", [object], .unit, receiver: values[0], arguments: [values[1]], interface: true)) }
            if name == "__jvmListModified", let list = values.first {
                let field = JVMField(owner: "java/util/AbstractList", name: "modCount", type: .int, access: 4)
                let old = try value(.int)
                instructions.append(.getField(field, list, old))
                let one = try constant(.int(1), .int)
                let next = try value(.int)
                instructions.append(.binary(.add, old, one, next))
                instructions.append(.putField(field, list, next))
                return JVMIntrinsicResult(value: nil)
            }
            if let operation = program.platformOperations[name] { return JVMIntrinsicResult(value: try platformOperation(operation, arguments: values, result: resultType)) }
            if ["__jvmPrint", "__jvmPrintln", "__jvmNewline"].contains(name) {
                instructions.append(.print(values.first, newline: name != "__jvmPrint")); return JVMIntrinsicResult(value: nil)
            }
            throw fail("Unknown JVM stdlib platform operation.", id)
        }
        if fq == "kotlin/Char", args.count == 1 { return JVMIntrinsicResult(value: try charFromCode(requireValue(args[0].expr))) }
        if fq.hasPrefix("kotlin/"), resultType.referenceName?.hasPrefix("[") == true {
            let factory = name == "arrayOf" || name == "emptyArray" || name.hasSuffix("ArrayOf")
            let sized = name == "arrayOfNulls" || symbol.kind == .constructor
            guard factory || sized else { return nil }
            let element = try arrayComponent(resultType)
            let count: JVMValue
            if sized {
                guard args.count == 1 else { throw fail("JVM array construction requires a size.", id) }
                count = try convert(requireValue(args[0].expr), to: .int)
            } else { count = try constant(.int(Int32(args.count)), .int) }
            let result = try allocateArray(resultType, semantic: program.sema.bindings.exprType(for: id), count: count, id: id)
            if factory {
                for (i, arg) in args.enumerated() {
                    let index = try constant(.int(Int32(i)), .int), source = try convert(requireValue(arg.expr), to: element)
                    instructions.append(.arraySet(result, index, source))
                }
            }
            return JVMIntrinsicResult(value: result)
        }
        if fq.hasPrefix("kotlin/collections/"), ["listOf", "mutableListOf", "setOf", "mutableSetOf", "emptyList", "emptySet", "mutableMapOf", "mapOf", "emptyMap"].contains(name) {
            let map = name.lowercased().contains("map"), set = name.lowercased().contains("set")
            let items = try args.map { try requireValue($0.expr) }
            if !name.hasPrefix("mutable") {
                let kind = map ? "Map" : (set ? "Set" : "List")
                if items.isEmpty {
                    let facade = map ? "MapsKt" : (set ? "SetsKt" : "CollectionsKt")
                    return JVMIntrinsicResult(value: try jdkCall(
                        "kotlin/collections/" + facade, "empty" + kind, [],
                        .reference("java/util/" + kind, nullable: false), resolved: resultType
                    ))
                }
                if items.count == 1 {
                    if map {
                        let key = try jdkCall("kotlin/Pair", "getFirst", [], object, receiver: items[0])!
                        let value = try jdkCall("kotlin/Pair", "getSecond", [], object, receiver: items[0])!
                        return JVMIntrinsicResult(value: try jdkCall("java/util/Collections", "singletonMap", [object, object], .reference("java/util/Map", nullable: false), arguments: [key, value], resolved: resultType))
                    }
                    return JVMIntrinsicResult(value: try jdkCall("java/util/Collections", set ? "singleton" : "singletonList", [object], .reference("java/util/" + kind, nullable: false), arguments: items, resolved: resultType))
                }
                if !map && !set {
                    return JVMIntrinsicResult(value: try jdkCall("java/util/Arrays", "asList", [.reference("[Ljava/lang/Object;", nullable: false)], .reference("java/util/List", nullable: false), arguments: [try objectArray(items)], resolved: resultType))
                }
            }
            let owner = map ? "java/util/LinkedHashMap" : (set ? "java/util/LinkedHashSet" : "java/util/ArrayList")
            let collection = try constructJDK(owner)
            for item in items {
                if map {
                    let key = try jdkCall("kotlin/Pair", "getFirst", [], object, receiver: item)!
                    let value = try jdkCall("kotlin/Pair", "getSecond", [], object, receiver: item)!
                    _ = try jdkCall(owner, "put", [object, object], object, receiver: collection, arguments: [key, value])
                } else { _ = try jdkCall(owner, "add", [object], .boolean, receiver: collection, arguments: [item]) }
            }
            return JVMIntrinsicResult(value: try convert(collection, to: resultType))
        }
        return nil
    }
    func collectionCallIsExtension(_ id: ExprID) -> Bool {
        guard let callee = program.sema.bindings.callBinding(for: id)?.chosenCallee else { return false }
        if program.extensionSymbols.contains(callee)
            || context.jvmImports?.isExtension(callee) == true {
            return true
        }
        if let entry = program.textLibraryMethods[callee] {
            return entry.extensionReceiver != nil || entry.method.isStatic
        }
        if let method = program.methods[callee] { return method.isStatic }
        if let method = context.jvmImports?.method(for: callee) { return method.isStatic }
        return program.references[callee] != nil
    }

    func jvmListBinarySearch(receiver: JVMValue, args: [CallArgument], values: [JVMValue], id: ExprID) throws -> JVMValue {
        enum Overload {
            case natural
            case comparator
            case comparison
        }

        let sema = program.sema
        let binding = sema.bindings.callBinding(for: id)
        let signature = binding.flatMap { sema.symbols.functionSignature(for: $0.chosenCallee) }
        func isComparatorArgument(_ index: Int) -> Bool {
            guard args.indices.contains(index) else { return false }
            if args[index].label.map(context.interner.resolve) == "comparator" { return true }
            if let expressionType = sema.bindings.exprTypes[args[index].expr],
               let loweredType = try? program.type(expressionType),
               loweredType.referenceName == "java/util/Comparator" {
                return true
            }
            return values[index].type.referenceName == "java/util/Comparator"
        }
        func functionArity(_ index: Int) -> Int? {
            guard args.indices.contains(index),
                  let expressionType = sema.bindings.exprTypes[args[index].expr],
                  case let .functionType(function) = sema.types.kind(of: expressionType) else {
                return nil
            }
            return function.params.count
        }
        let firstParameterIsInt = signature?.parameterTypes.first.map { parameter in
            if case .primitive(.int, _) = sema.types.kind(of: parameter) { return true }
            return false
        } ?? false
        let overload: Overload
        if signature?.parameterTypes.count == 4 || args.contains(where: { $0.label.map(context.interner.resolve) == "comparator" })
            || isComparatorArgument(1) || functionArity(args.count - 1) == 2 {
            overload = .comparator
        } else if signature?.parameterTypes.count == 1 || firstParameterIsInt
            || args.contains(where: { $0.label.map(context.interner.resolve) == "comparison" })
            || functionArity(args.count - 1) == 1 {
            overload = .comparison
        } else if signature == nil || signature?.parameterTypes.count == 3 {
            overload = .natural
        } else {
            throw fail("Unsupported JVM List.binarySearch overload.", id)
        }

        let listType = JVMValueType.reference("java/util/List", nullable: false)
        let objectType = JVMValueType.reference("java/lang/Object", nullable: true)
        let intType = JVMValueType.int
        let callableType = JVMValueType.reference("kotlin/jvm/functions/Function1", nullable: false)
        let parameterTypes: [JVMValueType]
        let parameterNames: [String]
        let defaultedParameters: Set<Int>
        switch overload {
        case .natural:
            parameterTypes = [.reference("java/lang/Comparable", nullable: true), intType, intType]
            parameterNames = ["element", "fromIndex", "toIndex"]
            defaultedParameters = [1, 2]
        case .comparator:
            parameterTypes = [objectType, .reference("java/util/Comparator", nullable: false), intType, intType]
            parameterNames = ["element", "comparator", "fromIndex", "toIndex"]
            defaultedParameters = [2, 3]
        case .comparison:
            parameterTypes = [intType, intType, callableType]
            parameterNames = ["fromIndex", "toIndex", "comparison"]
            defaultedParameters = [0, 1]
        }

        guard args.count == values.count else { throw fail("JVM collection argument mismatch.", id) }
        var ordered = Array<JVMValue?>(repeating: nil, count: parameterTypes.count)
        var nextPositionalParameter = 0
        for (sourceIndex, argument) in args.enumerated() {
            let label = argument.label.map(context.interner.resolve)
            let argumentIsFunction: Bool = {
                if let argumentType = sema.bindings.exprTypes[argument.expr],
                   case .functionType = sema.types.kind(of: argumentType) {
                    return true
                }
                return values[sourceIndex].type.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true
            }()
            let parameterIndex: Int
            if let label, let labeledIndex = parameterNames.firstIndex(of: label) {
                parameterIndex = labeledIndex
            } else if case .comparison = overload,
                      sourceIndex == args.count - 1,
                      argumentIsFunction {
                parameterIndex = 2
            } else if signature?.parameterTypes.count == parameterTypes.count,
                      let mapped = binding?.parameterMapping[sourceIndex],
                      parameterTypes.indices.contains(mapped) {
                parameterIndex = mapped
            } else {
                parameterIndex = nextPositionalParameter
            }
            guard parameterTypes.indices.contains(parameterIndex), ordered[parameterIndex] == nil else {
                throw fail("Invalid JVM List.binarySearch argument mapping.", id)
            }
            ordered[parameterIndex] = values[sourceIndex]
            nextPositionalParameter = max(nextPositionalParameter, parameterIndex + 1)
        }

        var defaultMask: Int32 = 0
        var invocationArguments = [try convert(receiver, to: listType)]
        for index in parameterTypes.indices {
            if let value = ordered[index] {
                invocationArguments.append(value)
            } else {
                guard defaultedParameters.contains(index) else {
                    throw fail("JVM collection argument mismatch.", id)
                }
                defaultMask |= Int32(1) << Int32(index)
                invocationArguments.append(try zero(parameterTypes[index]))
            }
        }
        let mask = try constant(.int(defaultMask), .int)
        let marker = try constant(.null, objectType)
        invocationArguments += [mask, marker]
        let invocationTypes = [listType] + parameterTypes + [.int, objectType]
        guard let result = try jdkCall(
            "kotlin/collections/CollectionsKt",
            "binarySearch$default",
            invocationTypes,
            .int,
            arguments: invocationArguments,
            resolved: .int
        ) else {
            throw fail("JVM List.binarySearch must return Int.", id)
        }
        return result
    }

    // Unboxed unsigned arrays implement Collection in their boxed value-class
    // representation. Use the selected override's ordinary collection interface
    // contract rather than a guessed method on the physical primitive array.
    func unsignedArrayCollectionOverride(_ receiver: ExprID, id: ExprID) -> Bool {
        guard let type = try? program.expressionType(receiver),
              case .unsignedArray = type,
              let selected = program.sema.bindings.callBinding(for: id)?.chosenCallee,
              let declaration = program.sema.symbols.symbol(selected),
              let parent = program.sema.symbols.parentSymbol(for: selected),
              let collection = program.sema.symbols.lookup(fqName: ["kotlin", "collections", "Collection"].map(context.interner.intern)),
              parent == collection || (declaration.flags.contains(.overrideMember) && program.sema.types.isNominalSubtypeSymbol(parent, of: collection)),
              let collectionDeclaration = program.sema.symbols.symbol(collection) else { return false }
        return program.sema.symbols.lookupAll(fqName: collectionDeclaration.fqName + [declaration.name]).contains {
            program.sema.symbols.symbol($0)?.kind == declaration.kind
        }
    }

    func intrinsicMember(_ receiverID: ExprID, name: InternedString, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        let member = context.interner.resolve(name)
        if member == "readBytes", args.isEmpty, let callee = program.sema.bindings.callBinding(for: id)?.chosenCallee,
           program.sema.symbols.externalLinkName(for: callee) == "__kk_input_stream_readAllBytes" {
            return JVMIntrinsicResult(value: try jdkCall(
                "kotlin/io/ByteStreamsKt", "readBytes", [.reference("java/io/InputStream", nullable: false)],
                .reference("[B", nullable: false), arguments: [requireValue(receiverID)]
            ))
        }
        if let sourceType = try? program.expressionType(receiverID), sourceType.referenceName == "java/lang/Object" {
            // `x.toString()`/`hashCode()` on a nullable Any? resolve to the
            // null-safe kotlin extensions; a virtual call would NPE. Emit the
            // JDK equivalents (String.valueOf / Objects.hashCode). `equals` on
            // a nullable receiver is rejected in Sema, so it never reaches us.
            // Do not evaluate the receiver before knowing that one of these
            // members applies: later intrinsic families may own the call.
            if sourceType.isNullable {
                let objectParam: JVMValueType = .reference("java/lang/Object", nullable: true)
                if member == "toString", args.isEmpty {
                    return JVMIntrinsicResult(value: try jdkCall("java/lang/String", "valueOf", [objectParam], .string, arguments: [requireValue(receiverID)]))
                }
                if member == "hashCode", args.isEmpty {
                    return JVMIntrinsicResult(value: try jdkCall("java/util/Objects", "hashCode", [objectParam], .int, arguments: [requireValue(receiverID)]))
                }
            }
            if ["hashCode", "toString"].contains(member), args.isEmpty {
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Object", member, [], member == "hashCode" ? .int : .string, receiver: requireValue(receiverID)))
            }
            if member == "equals", args.count == 1 {
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Object", member, [.reference("java/lang/Object", nullable: true)], .boolean, receiver: requireValue(receiverID), arguments: [requireValue(args[0].expr)]))
            }
        }
        if let sourceType = try? program.expressionType(receiverID), sourceType.referenceName == "java/nio/file/Path", args.isEmpty {
            let pathType: JVMValueType = .reference("java/nio/file/Path", nullable: false)
            let path = try convert(requireValue(receiverID), to: pathType)
            switch member {
            case "absolute":
                return JVMIntrinsicResult(value: try jdkCall("java/nio/file/Path", "toAbsolutePath", [], pathType, receiver: path, interface: true, resolved: program.expressionType(id)))
            case "notExists", "isRegularFile":
                let linkOption: JVMValueType = .reference("java/nio/file/LinkOption", nullable: false)
                let optionsType = JVMValueType.reference("[Ljava/nio/file/LinkOption;", nullable: false)
                let options = try value(optionsType)
                instructions.append(.newArray(linkOption, count: try constant(.int(0), .int), result: options))
                return JVMIntrinsicResult(value: try jdkCall("java/nio/file/Files", member, [pathType, optionsType], .boolean, arguments: [path, options], resolved: program.expressionType(id)))
            default:
                break
            }
        }
        let textName = program.sema.bindings.callBinding(for: id).flatMap { textStubName($0.chosenCallee) } ?? member
        if let text = try stringMember(receiverID, name: textName, args: args, id: id) { return text }
        if let scalar = try scalarMember(receiverID, name: member, args: args, id: id) { return scalar }
        if member == "floorDiv", let floor = try numericFloorDiv(receiverID, args: args, id: id) { return floor }
        // Coroutine members on function values are more specific than the
        // generic reflection-callback family. Select them before reflection can
        // speculatively evaluate the receiver.
        if let coroutine = try coroutineMember(receiverID, name: member, args: args, id: id) { return coroutine }
        if let reflection = try reflectionMember(receiverID, name: member, args: args, id: id) { return reflection }
        guard let sourceType = try? program.expressionType(receiverID) else { return nil }
        if member == "contains", args.count == 1, sourceType.referenceName == "[C" {
            return JVMIntrinsicResult(value: try jdkCall(
                "kotlin/collections/ArraysKt", member, [sourceType, .char], .boolean,
                arguments: [requireValue(receiverID), requireValue(args[0].expr)]
            ))
        }
        if member == "contains", args.count == 1, sourceType.referenceName == "kotlin/ranges/IntProgression" {
            return JVMIntrinsicResult(value: try jdkCall(
                "kotlin/collections/CollectionsKt", member,
                [.reference("java/lang/Iterable", nullable: false), .reference("java/lang/Object", nullable: true)],
                .boolean, arguments: [requireValue(receiverID), requireValue(args[0].expr)]
            ))
        }
        if sourceType.referenceName == "kotlin/ranges/ClosedFloatingPointRange" {
            let comparable: JVMValueType = .reference("java/lang/Comparable", nullable: false)
            let receiver = try requireValue(receiverID)
            switch member {
            case "contains" where args.count == 1 && args.allSatisfy({ $0.label == nil && !$0.isSpread }):
                return JVMIntrinsicResult(value: try jdkCall(
                    "kotlin/ranges/ClosedFloatingPointRange", member, [comparable], .boolean,
                    receiver: receiver, arguments: [requireValue(args[0].expr)], interface: true
                ))
            case "isEmpty" where args.isEmpty:
                return JVMIntrinsicResult(value: try jdkCall(
                    "kotlin/ranges/ClosedFloatingPointRange", member, [], .boolean,
                    receiver: receiver, interface: true
                ))
            case "lessThanOrEquals" where args.count == 2 && args.allSatisfy({ $0.label == nil && !$0.isSpread }):
                return JVMIntrinsicResult(value: try jdkCall(
                    "kotlin/ranges/ClosedFloatingPointRange", member, [comparable, comparable], .boolean,
                    receiver: receiver, arguments: try args.map { try requireValue($0.expr) }, interface: true
                ))
            default:
                break
            }
        }
        if sourceType.referenceName == "kotlin/properties/Delegates", ["notNull", "observable", "vetoable"].contains(member) {
            let receiver = try requireValue(receiverID)
            let object: JVMValueType = .reference("java/lang/Object", nullable: true)
            let parameters: [JVMValueType] = member == "notNull" ? [] : [object, .reference("kotlin/jvm/functions/Function3", nullable: false)]
            let ordered = try arguments(args, binding: program.sema.bindings.callBinding(for: id), parameters: parameters, declarations: nil, id: id)
            return JVMIntrinsicResult(value: try jdkCall("kotlin/properties/Delegates", member, parameters, .reference("kotlin/properties/ReadWriteProperty", nullable: false), receiver: receiver, arguments: ordered.values))
        }
        if sourceType.referenceName == "kotlin/Lazy" {
            let object = try requireValue(receiverID)
            if member == "value", args.isEmpty { return JVMIntrinsicResult(value: try jdkCall("kotlin/Lazy", "getValue", [], .reference("java/lang/Object", nullable: true), receiver: object, interface: true, resolved: program.expressionType(id))) }
            if member == "isInitialized", args.isEmpty { return JVMIntrinsicResult(value: try jdkCall("kotlin/Lazy", "isInitialized", [], .boolean, receiver: object, interface: true)) }
        }
        if ["kotlin/reflect/KProperty", "kotlin/reflect/KMutableProperty"].contains(sourceType.referenceName ?? ""), member == "name", args.isEmpty {
            return JVMIntrinsicResult(value: try jdkCall("kotlin/reflect/KCallable", "getName", [], .string, receiver: requireValue(receiverID), interface: true))
        }
        let binding = program.sema.bindings.callBinding(for: id)
        let builtinHOF = binding.flatMap { program.sema.symbols.symbol($0.chosenCallee) }?.fqName.starts(with: KnownCompilerNames(interner: context.interner).kotlinCollectionsPackage) == true
        let intrinsicHOF = binding == nil && higherOrderReceiver(receiverID) && args.last.flatMap { functionType($0.expr) } != nil
        if ["map", "filter", "forEach", "fold", "reduce"].contains(member), (builtinHOF || intrinsicHOF), higherOrderReceiver(receiverID) {
            return JVMIntrinsicResult(value: try higherOrder(receiverID, operation: member, args: args, id: id))
        }
        if let aggregate = try collectionAggregateMember(receiverID, name: member, args: args, id: id) { return aggregate }
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        if member == "to", let binding = program.sema.bindings.callBinding(for: id),
           let symbol = program.sema.symbols.symbol(binding.chosenCallee), symbol.fqName == KnownCompilerNames(interner: context.interner).kotlinToFQName, args.count == 1 {
            let left = try convert(requireValue(receiverID), to: object), right = try convert(requireValue(args[0].expr), to: object)
            return JVMIntrinsicResult(value: try constructJDK("kotlin/Pair", parameters: [object, object], arguments: [left, right]))
        }
        guard var owner = sourceType.referenceName else { return nil }
        if ["getOrElse", "getOrPut"].contains(member),
           let semantic = program.sema.bindings.exprType(for: receiverID),
           let map = program.sema.symbols.lookup(fqName: ["kotlin", "collections", "Map"].map(context.interner.intern)),
           case let .classType(nominal) = program.sema.types.kind(of: program.sema.types.makeNonNullable(semantic)),
           program.sema.types.isNominalSubtypeSymbol(nominal.classSymbol, of: map),
           program.sema.bindings.callBinding(for: id).map({ binding in
               let name = program.sema.symbols.symbol(binding.chosenCallee)?.fqName.map(context.interner.resolve) ?? []
               return name.starts(with: ["kotlin", "collections"])
           }) ?? true {
            return try collectionDefaultValueMember(receiverID, owner: "java/util/Map", member: member, args: args, id: id)
        }
        if owner.hasPrefix("["), member == "copyInto" {
            guard let sourceComponent = try? arrayComponent(sourceType), args.count <= 4 else {
                throw fail("JVM array copyInto requires a compatible array and at most four arguments.", id)
            }
            let source = try requireValue(receiverID)
            var supplied: [Int: JVMValue] = [:]
            let binding = program.sema.bindings.callBinding(for: id)
            for (position, arg) in args.enumerated() {
                let index = binding?.parameterMapping[position]
                    ?? arg.label.flatMap { label in ["destination": 0, "destinationOffset": 1, "startIndex": 2, "endIndex": 3][context.interner.resolve(label)] }
                    ?? position
                guard (0..<4).contains(index), supplied[index] == nil else {
                    throw fail("Invalid JVM array copyInto argument mapping.", id)
                }
                supplied[index] = try requireValue(arg.expr)
            }
            guard let rawDestination = supplied[0] else { throw fail("JVM array copyInto requires a destination.", id) }
            let destination = try convert(rawDestination, to: source.type)
            guard (try? arrayComponent(destination.type)) == sourceComponent else {
                throw fail("JVM array copyInto requires matching array element types.", id)
            }
            let destinationOffset = try convert(supplied[1] ?? constant(.int(0), .int), to: .int)
            let startIndex = try convert(supplied[2] ?? constant(.int(0), .int), to: .int)
            let endIndex: JVMValue
            if let explicitEnd = supplied[3] { endIndex = try convert(explicitEnd, to: .int) }
            else {
                endIndex = try value(.int)
                instructions.append(.arrayLength(source, endIndex))
            }
            let count = try value(.int)
            instructions.append(.binary(.subtract, endIndex, startIndex, count))
            _ = try jdkCall("java/lang/System", "arraycopy", [.reference("java/lang/Object", nullable: false), .int, .reference("java/lang/Object", nullable: false), .int, .int], .unit, arguments: [source, startIndex, destination, destinationOffset, count])
            return JVMIntrinsicResult(value: try convert(destination, to: program.expressionType(id)))
        }
        if ["java/lang/Number", "java/lang/Byte", "java/lang/Short", "java/lang/Integer", "java/lang/Long", "java/lang/Float", "java/lang/Double"].contains(owner) {
            let conversions: [String: (String, JVMValueType)] = ["toByte": ("byteValue", .byte), "toShort": ("shortValue", .short), "toInt": ("intValue", .int), "toLong": ("longValue", .long), "toFloat": ("floatValue", .float), "toDouble": ("doubleValue", .double)]
            if let conversion = conversions[member], args.isEmpty {
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Number", conversion.0, [], conversion.1, receiver: requireValue(receiverID)))
            }
        }
        if owner.hasPrefix("["), member == "get", args.count == 1 {
            return JVMIntrinsicResult(value: try indexedGet(receiverID, [args[0].expr], id))
        }
        if owner.hasPrefix("["), member == "set", args.count == 2 {
            try indexedSet(receiverID, [args[0].expr], args[1].expr, id); return JVMIntrinsicResult(value: nil)
        }
        if member == "indices", args.isEmpty, owner == "[I" || owner.hasPrefix("[L") || owner.hasPrefix("[[") {
            let array: JVMValueType = .reference(owner == "[I" ? "[I" : "[Ljava/lang/Object;", nullable: false)
            return JVMIntrinsicResult(value: try jdkCall("kotlin/collections/ArraysKt", "getIndices", [array], .reference("kotlin/ranges/IntRange", nullable: false), arguments: [requireValue(receiverID)]))
        }
        if member == "lastIndex", args.isEmpty, owner == "[I" || owner.hasPrefix("[L") || owner.hasPrefix("[[") {
            let array: JVMValueType = .reference(owner == "[I" ? "[I" : "[Ljava/lang/Object;", nullable: false)
            return JVMIntrinsicResult(value: try jdkCall("kotlin/collections/ArraysKt", "getLastIndex", [array], .int, arguments: [requireValue(receiverID)]))
        }
        if owner.hasPrefix("["), member == "size", args.isEmpty {
            let source = try requireValue(receiverID), result = try value(.int)
            instructions.append(.arrayLength(source, result)); return JVMIntrinsicResult(value: result)
        }
        if owner == "kotlin/sequences/Sequence", ["sum", "average"].contains(member), args.isEmpty {
            return JVMIntrinsicResult(value: try sequenceAggregate(receiverID, member: member, id: id))
        }
        if member == "toTypedArray", args.isEmpty,
           let symbol = program.sema.symbols.lookup(fqName: ["kotlin", "collections", "Collection"].map(context.interner.intern)),
           let receiverType = program.sema.bindings.exprType(for: receiverID),
           program.sema.types.isSubtype(receiverType, program.sema.types.make(.classType(ClassType(classSymbol: symbol)))) {
            let collection = JVMValueType.reference("java/util/Collection", nullable: false)
            let array = JVMValueType.reference("[Ljava/lang/Object;", nullable: false)
            let source = try convert(requireValue(receiverID), to: collection)
            let emptyArray = try allocateArray(
                program.expressionType(id), semantic: program.sema.bindings.exprType(for: id),
                count: constant(.int(0), .int), id: id
            )
            return JVMIntrinsicResult(value: try jdkCall(
                "java/util/Collection", "toArray", [array], array, receiver: source,
                arguments: [emptyArray], interface: true, resolved: program.expressionType(id)
            ))
        }
        let collections: Set<String> = ["java/util/ArrayList", "java/util/HashMap", "java/util/LinkedHashMap", "java/util/LinkedHashSet", "java/lang/Iterable", "java/util/Iterator", "java/util/ListIterator", "java/util/Collection", "java/util/List", "kotlin/enums/EnumEntries", "java/util/Set", "java/util/Map", "kotlin/text/MatchGroupCollection"]
        if !collections.contains(owner),
           let selectedOwner = try? mappedBuiltinMemberOwner(id),
           collections.contains(selectedOwner) {
            owner = selectedOwner
        }
        if unsignedArrayCollectionOverride(receiverID, id: id) {
            owner = "java/util/Collection"
        }
        if collections.contains(owner) {
            let directSuperOwner = directConcreteSuperOwner(receiverID)
            if member == "withIndex", args.isEmpty {
                let iterableType = JVMValueType.reference("java/lang/Iterable", nullable: false)
                let source = try convert(requireValue(receiverID), to: iterableType)
                return JVMIntrinsicResult(value: try jdkCall(
                    "kotlin/collections/CollectionsKt",
                    "withIndex",
                    [iterableType],
                    iterableType,
                    arguments: [source],
                    resolved: program.expressionType(id)
                ))
            }
            if member == "sortedWith", args.count == 1 {
                let iterableType = JVMValueType.reference("java/lang/Iterable", nullable: false)
                let comparatorType = JVMValueType.reference("java/util/Comparator", nullable: false)
                let source = try convert(requireValue(receiverID), to: iterableType)
                let comparator = try convert(requireValue(args[0].expr), to: comparatorType)
                return JVMIntrinsicResult(value: try jdkCall(
                    "kotlin/collections/CollectionsKt",
                    "sortedWith",
                    [iterableType, comparatorType],
                    .reference("java/util/List", nullable: false),
                    arguments: [source, comparator],
                    resolved: program.expressionType(id)
                ))
            }
            if directSuperOwner == nil, ["hashCode", "toString"].contains(member), args.isEmpty {
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Object", member, [], member == "hashCode" ? .int : .string, receiver: requireValue(receiverID)))
            }
            if directSuperOwner == nil, member == "equals", args.count == 1 {
                let receiver = try requireValue(receiverID), argument = try requireValue(args[0].expr)
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Object", member, [object], .boolean, receiver: receiver, arguments: [argument]))
            }
            if let selected = try mappedBuiltinMemberOwner(id), collections.contains(selected),
               selected != "java/lang/Iterable" || member == "iterator" { owner = selected }
            if owner == "java/util/ArrayList" { owner = "java/util/List" }
            if owner == "java/util/LinkedHashSet" { owner = "java/util/Set" }
            if owner == "java/util/LinkedHashMap" || owner == "java/util/HashMap" { owner = "java/util/Map" }
            if owner == "java/util/List", args.isEmpty, member == "sort" || member == "sortDescending" {
                try requireMutableCollection(receiverID, at: id)
                let receiver = try requireValue(receiverID)
                var parameters: [JVMValueType] = [.reference(owner, nullable: false)]
                var values = [receiver]
                if member == "sortDescending" {
                    let comparatorType = JVMValueType.reference("java/util/Comparator", nullable: false)
                    guard let comparator = try jdkCall("java/util/Collections", "reverseOrder", [], comparatorType) else {
                        throw fail("JVM reverseOrder must return a comparator.", id)
                    }
                    parameters.append(comparatorType)
                    values.append(comparator)
                }
                return JVMIntrinsicResult(value: try jdkCall("java/util/Collections", "sort", parameters, .unit, arguments: values))
            }
            if member == "isNullOrEmpty", args.isEmpty,
               ["java/util/Collection", "java/util/List", "java/util/Set", "java/util/Map"].contains(owner) {
                return try collectionIsNullOrEmpty(receiverID, owner: owner)
            }
            let isIteratorRemove = owner == "java/util/Iterator" && member == "remove"
            // Sema's chosen callee is authoritative for member vs extension:
            // when it picked a Kotlin extension, the fixed JDK member signature
            // below would miscompile the call (e.g. Collection.removeAll for
            // MutableCollection.removeAll(Array)). Members that keep bespoke
            // intrinsic lowering for their extension callees stay on this path.
            let isConditionalMapRemove = owner == "java/util/Map" && member == "remove" && args.count == 2
                && binding.flatMap { program.sema.symbols.symbol($0.chosenCallee) }?.fqName
                    == ["kotlin", "collections", "remove"].map(context.interner.intern)
            if !isConditionalMapRemove,
               !["filterKeys", "filterValues", "mapKeys", "mapValues", "getOrElse", "getOrPut", "forEach"].contains(member),
               collectionCallIsExtension(id) {
                return nil
            }
            if ["set", "add", "addAll", "addFirst", "addLast", "remove", "removeAll", "removeAt", "removeFirst", "removeLast", "put", "putIfAbsent", "putAll", "clear"].contains(member), owner != "java/util/ListIterator", !isIteratorRemove { try requireMutableCollection(receiverID, at: id) }
            if ["set", "add", "addAll", "addFirst", "addLast", "put", "putIfAbsent", "putAll"].contains(member), owner != "java/util/ListIterator" { try requireWritableArguments(receiverID, at: id) }
            if ["getOrElse", "getOrPut"].contains(member), ["java/util/List", "java/util/Map"].contains(owner) {
                return try collectionDefaultValueMember(receiverID, owner: owner, member: member, args: args, id: id)
            }
            let invocationOwner = directSuperOwner ?? owner
            let receiverValue: JVMValue
            if case let .unsignedArray(primitive, _) = sourceType,
               unsignedArrayCollectionOverride(receiverID, id: id) {
                // The non-null/safe-call path can retain the physical primitive
                // array type. Restore the semantic carrier before interface boxing.
                receiverValue = try convert(requireValue(receiverID), to: .unsignedArray(primitive, nullable: false))
            } else {
                receiverValue = try requireValue(receiverID)
            }
            let isSuperCall = isSuper(receiverID)
            let source = isSuperCall
                ? receiverValue
                : try convert(receiverValue, to: .reference(invocationOwner, nullable: false))
            let result = try program.expressionType(id)
            if member == "forEach", owner == "java/util/Map" {
                guard args.count == 1, !args[0].isSpread,
                      let signature = functionType(args[0].expr),
                      signature.params.count == 1 || signature.params.count == 2
                else { throw fail("JVM Map forEach requires a callback.", id) }
                // Evaluate the callback argument before creating the iterator so a
                // non-literal callback's side effects happen before iteration, matching
                // kotlinc's argument-before-body order. A lambda literal is captured
                // before it is lowered as a closure so a non-local return can inline into
                // the enclosing function; the two-argument (K, V) overload is not inline
                // in Kotlin, so it keeps the closure path and rejects a non-local return.
                let inlined: InlineLambda? = {
                    guard signature.params.count == 1, case .lambdaLiteral = arena.expr(args[0].expr) else { return nil }
                    return InlineLambda(id: args[0].expr, scopes: scopes, dispatch: thisValue, receiver: extensionValue, contexts: contextualReceivers, returns: inlineReturns, arguments: inlineArguments, lexicalLambda: lambdaID, stack: inlineStack)
                }()
                let callback = inlined == nil ? try requireValue(args[0].expr) : nil
                let entries = try jdkCall("java/util/Map", "entrySet", [], .reference("java/util/Set", nullable: false), receiver: source, interface: true)!
                let iterator = try jdkCall("java/lang/Iterable", "iterator", [], .reference("java/util/Iterator", nullable: false), receiver: entries, interface: true)!
                let test = label(), end = label()
                mark(test)
                let hasNext = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
                instructions.append(.jumpIfFalse(hasNext, end))
                let entry = try jdkCall("java/util/Iterator", "next", [], object, receiver: iterator, interface: true)!
                if signature.params.count == 2 {
                    let key = try jdkCall("java/util/Map$Entry", "getKey", [], object, receiver: entry, interface: true)!
                    let value = try jdkCall("java/util/Map$Entry", "getValue", [], object, receiver: entry, interface: true)!
                    _ = try invoke(callback!, signature: signature, arguments: [key, value], resultType: .unit)
                } else if let inlined {
                    _ = try expandLambda(inlined, values: [try convert(entry, to: program.type(signature.params[0]))], id: id)
                } else {
                    _ = try invoke(callback!, signature: signature, arguments: [entry], resultType: .unit)
                }
                if !terminated { jump(test) }
                mark(end)
                return JVMIntrinsicResult(value: nil)
            }
            var values: [JVMValue] = []
            for arg in args { values.append(try requireValue(arg.expr)) }
            let parameters: [JVMValueType], returns: JVMValueType, actual: String
            switch member {
            case "size": actual = "size"; parameters = []; returns = .int
            case "hashCode": actual = member; parameters = []; returns = .int
            case "toString": actual = member; parameters = []; returns = .string
            case "equals": actual = member; parameters = [object]; returns = .boolean
            case "binarySearch":
                guard ["java/util/List", "java/util/ArrayList"].contains(owner) else {
                    throw fail("Unsupported JVM collection member: \(member).", id)
                }
                return JVMIntrinsicResult(value: try jvmListBinarySearch(receiver: source, args: args, values: values, id: id))
            case "entries": actual = "entrySet"; parameters = []; returns = .reference("java/util/Set", nullable: false)
            case "keys": actual = "keySet"; parameters = []; returns = .reference("java/util/Set", nullable: false)
            case "values": actual = "values"; parameters = []; returns = .reference("java/util/Collection", nullable: false)
            case "filterKeys", "filterValues", "mapKeys", "mapValues":
                guard owner == "java/util/Map", values.count == 1,
                      let signature = functionType(args[0].expr), signature.params.count == 1
                else { throw fail("JVM Map transforms require a one-argument callback.", id) }
                let destination = try constructJDK("java/util/LinkedHashMap")
                let entries = try jdkCall("java/util/Map", "entrySet", [], .reference("java/util/Set", nullable: false), receiver: source, interface: true)!
                let iterator = try jdkCall("java/lang/Iterable", "iterator", [], .reference("java/util/Iterator", nullable: false), receiver: entries, interface: true)!
                let test = label(), advance = label(), end = label()
                mark(test)
                let hasNext = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
                instructions.append(.jumpIfFalse(hasNext, end))
                let entry = try jdkCall("java/util/Iterator", "next", [], object, receiver: iterator, interface: true)!
                let key = try jdkCall("java/util/Map$Entry", "getKey", [], object, receiver: entry, interface: true)!
                let value = try jdkCall("java/util/Map$Entry", "getValue", [], object, receiver: entry, interface: true)!
                var outputKey = key
                var outputValue = value
                if member == "mapKeys" {
                    outputKey = try invoke(values[0], signature: signature, arguments: [entry], resultType: object)!
                } else if member == "mapValues" {
                    outputValue = try invoke(values[0], signature: signature, arguments: [entry], resultType: object)!
                } else {
                    let selected = try invoke(
                        values[0],
                        signature: signature,
                        arguments: [member == "filterKeys" ? key : value],
                        resultType: .boolean
                    )!
                    instructions.append(.jumpIfFalse(selected, advance))
                }
                _ = try jdkCall("java/util/Map", "put", [object, object], object, receiver: destination, arguments: [outputKey, outputValue], interface: true)
                mark(advance)
                jump(test)
                mark(end)
                return JVMIntrinsicResult(value: try convert(destination, to: result))
            case "getOrElse", "getOrPut":
                guard owner == "java/util/Map", values.count == 2,
                      let signature = functionType(args[1].expr), signature.params.isEmpty
                else { throw fail("JVM Map default accessors require a zero-argument fallback.", id) }
                let stored = try jdkCall("java/util/Map", "get", [object], object, receiver: source, arguments: [values[0]], interface: true)!
                let answer = try value(result), fallback = label(), end = label()
                let null = try constant(.null, object), present = try value(.boolean)
                instructions.append(.referenceCompare(.notEqual, stored, null, present))
                instructions.append(.jumpIfFalse(present, fallback))
                instructions.append(.copy(try convert(stored, to: result), answer))
                jump(end)
                mark(fallback)
                let defaultValue = try invoke(values[1], signature: signature, arguments: [], resultType: result)
                guard let defaultValue else { throw fail("JVM Map fallback must produce a value.", id) }
                if member == "getOrPut" {
                    try requireMutableCollection(receiverID, at: id)
                    _ = try jdkCall("java/util/Map", "put", [object, object], object, receiver: source, arguments: [values[0], defaultValue], interface: true)
                }
                instructions.append(.copy(try convert(defaultValue, to: result), answer))
                mark(end)
                return JVMIntrinsicResult(value: answer)
            case "containsAll": actual = member; parameters = [.reference("java/util/Collection", nullable: false)]; returns = .boolean
            case "isEmpty" where owner == "java/lang/Iterable":
                let collectionOwners: Set<String> = [
                    "java/util/Collection", "java/util/List", "java/util/Set",
                    "java/util/ArrayList", "java/util/LinkedHashSet", "java/util/HashSet",
                    "kotlin/enums/EnumEntries"
                ]
                if let receiverOwner = source.type.referenceName, collectionOwners.contains(receiverOwner) {
                    return JVMIntrinsicResult(value: try jdkCall("java/util/Collection", "isEmpty", [], .boolean, receiver: source, interface: true))
                }
                let iterator = try jdkCall("java/lang/Iterable", "iterator", [], .reference("java/util/Iterator", nullable: false), receiver: source, interface: true)!
                let hasNext = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
                let empty = try value(.boolean)
                instructions.append(.binary(.equal, hasNext, try constant(.boolean(false), .boolean), empty))
                return JVMIntrinsicResult(value: empty)
            case "isEmpty", "hasNext", "hasPrevious": actual = member; parameters = []; returns = .boolean
            case "nextIndex", "previousIndex": actual = member; parameters = []; returns = .int
            case "iterator": actual = member; parameters = []; returns = .reference("java/util/Iterator", nullable: false)
            case "listIterator":
                actual = member
                parameters = args.isEmpty ? [] : [.int]
                returns = .reference("java/util/ListIterator", nullable: false)
            case "slice":
                guard owner == "java/util/List", values.count == 1,
                      (try? program.expressionType(args[0].expr))?.referenceName == "kotlin/ranges/IntRange" else {
                    throw fail("Unsupported JVM collection member: \(member).", id)
                }
                let range = values[0]
                let integer = JVMValueType.reference("java/lang/Integer", nullable: false)
                let startBoxed = try jdkCall("kotlin/ranges/IntRange", "getStart", [], integer, receiver: range)!
                let start = try convert(startBoxed, to: .int)
                let endBoxed = try jdkCall("kotlin/ranges/IntRange", "getEndInclusive", [], integer, receiver: range)!
                let end = try convert(endBoxed, to: .int)
                let exclusive = try value(.int)
                instructions.append(.binary(.add, end, try constant(.int(1), .int), exclusive))
                return JVMIntrinsicResult(value: try jdkCall("java/util/List", "subList", [.int, .int], .reference("java/util/List", nullable: false), receiver: source, arguments: [start, exclusive], interface: true, resolved: result))
            case "subList": actual = member; parameters = [.int, .int]; returns = .reference("java/util/List", nullable: false)
            case "next", "previous": actual = member; parameters = []; returns = object
            case "get": actual = member; parameters = [["java/util/List", "kotlin/enums/EnumEntries"].contains(owner) ? .int : object]; returns = object
            case "set":
                actual = owner == "java/util/Map" ? "put" : "set"
                if owner == "java/util/ListIterator" { parameters = [object]; returns = .unit }
                else { parameters = [["java/util/List", "kotlin/enums/EnumEntries"].contains(owner) ? .int : object, object]; returns = object }
            case "indexOf", "lastIndexOf": actual = member; parameters = [object]; returns = .int
            case "add":
                actual = member
                if owner == "java/util/ListIterator" { parameters = [object]; returns = .unit }
                else if args.count == 2 { parameters = [.int, object]; returns = .unit }
                else { parameters = [object]; returns = .boolean }
            case "remove":
                actual = member
                if ["java/util/Iterator", "java/util/ListIterator"].contains(owner), args.isEmpty { parameters = []; returns = .unit }
                else if owner == "java/util/Map", args.count == 2 { parameters = [object, object]; returns = .boolean }
                else { parameters = [object]; returns = owner == "java/util/Map" ? object : .boolean }
            case "addFirst", "addLast":
                actual = member; parameters = [object]; returns = .unit
            case "removeFirst", "removeLast":
                actual = member; parameters = []; returns = object
            case "contains", "containsKey", "containsValue": actual = member; parameters = [object]; returns = .boolean
            case "addAll":
                actual = member
                parameters = args.count == 2 ? [.int, .reference("java/util/Collection", nullable: false)] : [.reference("java/util/Collection", nullable: false)]
                returns = .boolean
            case "removeAll", "retainAll": actual = member; parameters = [.reference("java/util/Collection", nullable: false)]; returns = .boolean
            case "removeAt": actual = "remove"; parameters = [.int]; returns = object
            case "putAll": actual = member; parameters = [.reference("java/util/Map", nullable: false)]; returns = .unit
            case "put", "putIfAbsent", "getOrDefault": actual = member; parameters = [object, object]; returns = object
            case "clear": actual = member; parameters = []; returns = .unit
            default: throw fail("Unsupported JVM collection member: \(member).", id)
            }
            guard values.count == parameters.count else { throw fail("JVM collection argument mismatch.", id) }
            var invocationArguments = values
            if let parameterMapping = binding?.parameterMapping {
                var ordered = Array<JVMValue?>(repeating: nil, count: parameters.count)
                for (sourceIndex, value) in values.enumerated() {
                    let parameterIndex = parameterMapping[sourceIndex] ?? sourceIndex
                    guard parameters.indices.contains(parameterIndex), ordered[parameterIndex] == nil else {
                        throw fail("Invalid JVM collection argument mapping.", id)
                    }
                    ordered[parameterIndex] = value
                }
                invocationArguments = try ordered.map { value in
                    guard let value else { throw fail("JVM collection argument mismatch.", id) }
                    return value
                }
            }
            let value = try jdkCall(invocationOwner, actual, parameters, returns, receiver: source, arguments: invocationArguments, interface: directSuperOwner == nil, special: isSuperCall, resolved: result == .unit ? returns : result)
            return JVMIntrinsicResult(value: result == .unit ? nil : value)
        }
        if owner == "kotlin/Pair", ["first", "second"].contains(member) {
            return JVMIntrinsicResult(value: try jdkCall(owner, member == "first" ? "getFirst" : "getSecond", [], object, receiver: requireValue(receiverID), resolved: program.expressionType(id)))
        }
        let throwable = program.sema.symbols.lookup(fqName: [context.interner.intern("kotlin"), context.interner.intern("Throwable")])
        let throwableType = throwable.map { program.sema.types.make(.classType(ClassType(classSymbol: $0))) }
        let semanticReceiver = program.sema.bindings.exprType(for: receiverID)
        let nonNullReceiver = semanticReceiver.map { program.sema.types.withNullability(.nonNull, for: $0) }
        if let throwableType, let nonNullReceiver, program.sema.types.isSubtype(nonNullReceiver, throwableType) {
            let receiver = try requireValue(receiverID)
            switch member {
            case "message" where args.isEmpty:
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "getMessage", [], .reference("java/lang/String", nullable: true), receiver: receiver))
            case "localizedMessage" where args.isEmpty:
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "getLocalizedMessage", [], .reference("java/lang/String", nullable: true), receiver: receiver))
            case "cause" where args.isEmpty:
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "getCause", [], .reference("java/lang/Throwable", nullable: true), receiver: receiver))
            case "stackTrace" where args.isEmpty:
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "getStackTrace", [], .reference("[Ljava/lang/StackTraceElement;", nullable: false), receiver: receiver))
            case "stackTrace" where args.count == 1:
                let stackTrace = try requireValue(args[0].expr)
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "setStackTrace", [.reference("[Ljava/lang/StackTraceElement;", nullable: false)], .unit, receiver: receiver, arguments: [stackTrace]))
            case "suppressed" where args.isEmpty:
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "getSuppressed", [], .reference("[Ljava/lang/Throwable;", nullable: false), receiver: receiver))
            case "getSuppressed" where args.isEmpty:
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "getSuppressed", [], .reference("[Ljava/lang/Throwable;", nullable: false), receiver: receiver))
            case "initCause" where args.count == 1:
                let cause = try requireValue(args[0].expr)
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "initCause", [.reference("java/lang/Throwable", nullable: true)], .reference("java/lang/Throwable", nullable: false), receiver: receiver, arguments: [cause]))
            case "addSuppressed" where args.count == 1:
                let exception = try requireValue(args[0].expr)
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "addSuppressed", [.reference("java/lang/Throwable", nullable: false)], .unit, receiver: receiver, arguments: [exception]))
            case "printStackTrace" where args.isEmpty:
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "printStackTrace", [], .unit, receiver: receiver))
            case "fillInStackTrace" where args.isEmpty:
                return JVMIntrinsicResult(value: try jdkCall("java/lang/Throwable", "fillInStackTrace", [], .reference("java/lang/Throwable", nullable: false), receiver: receiver))
            default:
                break
            }
        }
        return nil
    }
    func reifiedArrayElement(_ arg: TypeArg) -> TypeID? {
        switch arg { case let .invariant(t), let .out(t): return t; default: return nil }
    }
    func allocateArray(_ type: JVMValueType, semantic: TypeID?, count: JVMValue, id: ExprID) throws -> JVMValue {
        guard let semantic, isReifiableArray(semantic) else { throw fail("JVM array creation requires a reifiable element type.", id) }
        let result = try value(type), element = try arrayComponent(type)
        if case let .classType(t) = program.sema.types.kind(of: semantic), let arg = t.args.first,
           let component = reifiedArrayElement(arg) {
            if let token = try runtimeReifiedToken(component) {
                instructions.append(.copy(try convert(reflectiveArray(token.klass, count: count), to: type), result))
            } else if let name = program.reifiedUse(component) { instructions.append(.reifiedOperation(0, name, count, result)) }
            else { instructions.append(.newArray(element, count: count, result: result)) }
        } else { instructions.append(.newArray(element, count: count, result: result)) }
        return result
    }
    func isReifiableArray(_ id: TypeID) -> Bool {
        guard case let .classType(t) = program.sema.types.kind(of: program.specialized(id)), (try? program.className(t.classSymbol)) == "kotlin/Array" else { return true }
        guard let arg = t.args.first else { return false }
        let element: TypeID
        switch arg { case let .invariant(t), let .out(t): element = t; default: return true }
        if case .typeParam = program.sema.types.kind(of: element) { return program.isReifiedParameter(element) }
        return isReifiableArray(element)
    }
    func arrayComponent(_ type: JVMValueType) throws -> JVMValueType {
        guard let name = type.referenceName, name.hasPrefix("[") else { throw fail("Expected a JVM array.") }
        if case let .unsignedArray(p, _) = type { return .primitive(p) }
        let descriptor = String(name.dropFirst())
        switch descriptor {
        case "B": return .byte
        case "S": return .short
        case "C": return .char
        case "I": return .int
        case "J": return .long
        case "F": return .float
        case "D": return .double
        case "Z": return .boolean
        default:
            if descriptor.hasPrefix("[") { return .reference(descriptor, nullable: true) }
            guard descriptor.hasPrefix("L"), descriptor.hasSuffix(";") else { throw fail("Unsupported JVM array component.") }
            return .reference(String(descriptor.dropFirst().dropLast()), nullable: true)
        }
    }
    func directConcreteSuperOwner(_ receiver: ExprID) -> String? {
        guard isSuper(receiver),
              let type = try? program.expressionType(receiver),
              let name = type.referenceName
        else { return nil }
        if let imported = context.jvmImports?.classes[name] {
            return imported.isInterface ? nil : name
        }
        guard let semantic = program.sema.bindings.exprType(for: receiver),
              case let .classType(classType) = program.sema.types.kind(of: semantic),
              let symbol = program.sema.symbols.symbol(classType.classSymbol),
              symbol.kind == .class || symbol.kind == .enumClass
        else { return nil }
        return name
    }

    private func indexedJavaSuperOwner(_ receiver: ExprID, id: ExprID) -> (owner: String, isMap: Bool)? {
        guard let owner = directConcreteSuperOwner(receiver),
              let memberOwner = try? mappedBuiltinMemberOwner(id)
        else { return nil }
        let sourceClass = context.jvmImports?.classes[owner] == nil
        if (sourceClass || javaImportedTypeInherits(owner, "java/util/List")),
           javaImportedTypeInherits(memberOwner, "java/util/List") { return (owner, false) }
        if (sourceClass || javaImportedTypeInherits(owner, "java/util/Map")),
           javaImportedTypeInherits(memberOwner, "java/util/Map") { return (owner, true) }
        return nil
    }

    private func mappedIndexedJavaOwner(_ id: ExprID) throws -> String? {
        guard let owner = try mappedBuiltinMemberOwner(id) else { return nil }
        switch owner {
        case "java/util/ArrayList", "java/util/List":
            return "java/util/List"
        case "java/util/HashMap", "java/util/LinkedHashMap", "java/util/Map":
            return "java/util/Map"
        case "kotlin/enums/EnumEntries":
            return owner
        default:
            return nil
        }
    }

    private func isSafeChainIndexedReceiver(_ receiver: ExprID) -> Bool {
        guard !arena.isParenthesized(receiver) else { return false }
        switch arena.expr(receiver) {
        case .safeMemberCall:
            let chosen = program.sema.bindings.callBinding(for: receiver)?.chosenCallee
                ?? program.sema.bindings.identifierSymbol(for: receiver)
            guard let chosen else { return false }
            let memberResultType: TypeID?
            if let signature = program.sema.symbols.functionSignature(for: chosen) {
                memberResultType = signature.returnType
            } else {
                memberResultType = program.sema.symbols.propertyType(for: chosen)
            }
            return memberResultType.map { program.sema.types.nullability(of: $0) == .nonNull } ?? false
        case .indexedAccess:
            guard let valueType = program.sema.bindings.safeChainIndexedValueType(for: receiver) else { return false }
            return program.sema.types.nullability(of: valueType) == .nonNull
        default:
            return false
        }
    }

    func indexedGet(_ receiver: ExprID, _ indices: [ExprID], _ id: ExprID, precomputedReceiverValue: JVMValue? = nil) throws -> JVMValue? {
        if precomputedReceiverValue == nil, isSafeChainIndexedReceiver(receiver) {
            return try safeChainIndexedGet(receiver, indices, id)
        }
        if let superTarget = indexedJavaSuperOwner(receiver, id: id) {
            guard indices.count == 1 else { throw fail("JVM indexing requires one index.", id) }
            let any: JVMValueType = .reference("java/lang/Object", nullable: true)
            let parameters: [JVMValueType] = superTarget.isMap ? [any] : [.int]
            return try jdkCall(
                superTarget.owner, "get", parameters, any,
                receiver: requireValue(receiver), arguments: [requireValue(indices[0])],
                special: true, resolved: program.expressionType(id)
            )!
        }
        let args = indices.map { CallArgument(expr: $0) }
        if let call = try inlineCall(args, receiver: receiver, receiverValue: precomputedReceiverValue, id: id)
            ?? sourceCall(args, receiver: receiver, receiverValue: precomputedReceiverValue, id: id) { return call.value }
        guard indices.count == 1 else { throw fail("JVM indexing requires one index.", id) }
        let arguments = indices.map { CallArgument(expr: $0) }
        if let call = try textLibraryCall(arguments, receiver: receiver, id: id), let value = call.value { return value }
        if let call = try sourceCall(arguments, receiver: receiver, receiverValue: precomputedReceiverValue, id: id), let value = call.value {
            return try convert(value, to: program.expressionType(id))
        }
        var object = try requireValue(receiver)
        if let owner = try mappedIndexedJavaOwner(id) {
            object = try convert(object, to: .reference(owner, nullable: false))
        }
        return try indexedRead(object, index: requireValue(indices[0]), type: program.expressionType(id))
    }
    func indexedRead(_ object: JVMValue, index: JVMValue, type: JVMValueType) throws -> JVMValue {
        if object.type.referenceName == "java/util/ArrayList" {
            return try indexedRead(convert(object, to: .reference("java/util/List", nullable: false)), index: index, type: type)
        }
        if object.type.isCharSequence {
            let owner = object.type.referenceName!, source = try convert(object, to: .reference(owner, nullable: false))
            return try jdkCall(owner, "charAt", [.int], .char, receiver: source, arguments: [index], interface: owner == "java/lang/CharSequence")!
        }
        if object.type.referenceName?.hasPrefix("[") == true {
            let index = try convert(index, to: .int)
            let elementType = type == .unit ? try arrayComponent(object.type) : type
            let result = try value(elementType)
            instructions.append(.arrayGet(object, index, result)); return result
        }
        guard var owner = object.type.referenceName else { throw fail("Unsupported JVM indexed receiver.") }
        var receiver = object
        if context.jvmImports?.isJavaConcurrentMapClass(owner) == true {
            owner = "java/util/Map"
            receiver = try convert(object, to: .reference("java/util/Map", nullable: false))
        }
        guard ["java/util/List", "kotlin/enums/EnumEntries", "java/util/Map"].contains(owner) else { throw fail("Unsupported JVM indexed receiver.") }
        return try jdkCall(owner, "get", [["java/util/List", "kotlin/enums/EnumEntries"].contains(owner) ? .int : .reference("java/lang/Object", nullable: true)], .reference("java/lang/Object", nullable: true), receiver: receiver, arguments: [index], interface: true, resolved: type)!
    }

    private func safeChainIndexedGet(_ receiver: ExprID, _ indices: [ExprID], _ id: ExprID) throws -> JVMValue? {
        let receiverValue = try requireValue(receiver)
        let type = try program.expressionType(id)
        let result = type == .unit ? nil : try value(type)
        let nullCase = label(), end = label()
        let null = try constant(.null, .reference("java/lang/Object", nullable: true)), check = try value(.boolean)
        instructions.append(.referenceCompare(.notEqual, receiverValue, null, check))
        instructions.append(.jumpIfFalse(check, nullCase))
        let saved = evaluatedOperands
        defer { evaluatedOperands = saved }
        let nonNullType: JVMValueType
        if let name = receiverValue.type.referenceName { nonNullType = .reference(name, nullable: false) }
        else { nonNullType = receiverValue.type }
        evaluatedOperands[receiver] = try convert(receiverValue, to: nonNullType)
        let returned: JVMValue?
        do { returned = try indexedGet(receiver, indices, id, precomputedReceiverValue: evaluatedOperands[receiver]) }
        catch is JVMTerminatedExpression { returned = nil }
        if !terminated {
            if let result {
                if let returned {
                    instructions.append(.copy(try convert(returned, to: type), result))
                } else {
                    guard type.referenceName == "kotlin/Unit" else { throw fail("JVM safe indexed access must produce a value.", id) }
                    program.functionArities.insert(0)
                    instructions.append(.getStatic(JVMField(owner: "kotlin/Unit", name: "INSTANCE", type: .reference("kotlin/Unit", nullable: false), access: 0x19), result))
                }
            }
            jump(end)
        }
        mark(nullCase)
        if let result { instructions.append(.constant(.null, result)) }
        mark(end)
        return result
    }

    func requireWritableArguments(_ receiver: ExprID, at id: ExprID) throws {
        guard let semantic = program.sema.bindings.exprType(for: receiver), case let .classType(t) = program.sema.types.kind(of: semantic) else { return }
        for argument in t.args {
            switch argument {
            case .out, .star: throw fail("Cannot write through an out/star-projected JVM type.", id)
            case .invariant, .in: break
            }
        }
    }
    func requireMutableCollection(_ receiver: ExprID, at id: ExprID) throws {
        let sema = program.sema
        let mutableCollection = sema.symbols.lookup(fqName: ["kotlin", "collections", "MutableCollection"].map(context.interner.intern))
        let mutableMap = sema.symbols.lookup(fqName: ["kotlin", "collections", "MutableMap"].map(context.interner.intern))
        func mutable(_ type: TypeID) -> Bool {
            switch sema.types.kind(of: type) {
            case let .classType(t):
                let name = (try? program.className(t.classSymbol)) ?? ""
                if name.hasPrefix("kotlin/collections/Mutable") || name.hasPrefix("java/util/") { return true }
                if mutableCollection.map({ sema.types.isNominalSubtypeSymbol(t.classSymbol, of: $0) }) == true { return true }
                return mutableMap.map({ sema.types.isNominalSubtypeSymbol(t.classSymbol, of: $0) }) == true
            case let .typeParam(t): return sema.symbols.typeParameterUpperBounds(for: t.symbol).contains(where: mutable)
            default: return false
            }
        }
        guard let type = sema.bindings.exprType(for: receiver), mutable(type) else { throw fail("Cannot mutate a read-only JVM collection.", id) }
    }
    func indexedSet(_ receiver: ExprID, _ indices: [ExprID], _ source: ExprID, _ id: ExprID) throws {
        if let superTarget = indexedJavaSuperOwner(receiver, id: id) {
            guard indices.count == 1 else { throw fail("JVM indexing requires one index.", id) }
            let any: JVMValueType = .reference("java/lang/Object", nullable: true)
            let parameters: [JVMValueType] = superTarget.isMap ? [any, any] : [.int, any]
            _ = try jdkCall(
                superTarget.owner, superTarget.isMap ? "put" : "set", parameters, any,
                receiver: requireValue(receiver), arguments: [requireValue(indices[0]), requireValue(source)],
                special: true
            )
            return
        }
        let args = (indices + [source]).map { CallArgument(expr: $0) }
        if let _ = try inlineCall(args, receiver: receiver, id: id)
            ?? sourceCall(args, receiver: receiver, id: id) { return }
        guard indices.count == 1 else { throw fail("JVM indexing requires one index.", id) }
        var object = try requireValue(receiver)
        if let owner = try mappedIndexedJavaOwner(id) {
            object = try convert(object, to: .reference(owner, nullable: false))
        }
        let index = try requireValue(indices[0]), value = try requireValue(source)
        try requireWritableArguments(receiver, at: id)
        if object.type.referenceName?.hasPrefix("[") != true && object.type.referenceName != "java/lang/StringBuilder" { try requireMutableCollection(receiver, at: id) }
        try indexedWrite(object, index: index, source: value)
    }
    func indexedWrite(_ object: JVMValue, index: JVMValue, source: JVMValue) throws {
        if object.type.referenceName == "java/util/ArrayList" {
            try indexedWrite(convert(object, to: .reference("java/util/List", nullable: false)), index: index, source: source); return
        }
        if object.type.referenceName == "java/lang/StringBuilder" {
            _ = try jdkCall("java/lang/StringBuilder", "setCharAt", [.int, .char], .unit, receiver: object, arguments: [index, source]); return
        }
        if object.type.referenceName?.hasPrefix("[") == true {
            let index = try convert(index, to: .int), source = try convert(source, to: arrayComponent(object.type))
            instructions.append(.arraySet(object, index, source)); return
        }
        guard var owner = object.type.referenceName else { throw fail("Unsupported JVM indexed receiver.") }
        var receiver = object
        if context.jvmImports?.isJavaConcurrentMapClass(owner) == true {
            owner = "java/util/Map"
            receiver = try convert(object, to: .reference("java/util/Map", nullable: false))
        }
        guard ["java/util/List", "kotlin/enums/EnumEntries", "java/util/Map"].contains(owner) else { throw fail("Unsupported JVM indexed receiver.") }
        let any: JVMValueType = .reference("java/lang/Object", nullable: true)
        _ = try jdkCall(owner, ["java/util/List", "kotlin/enums/EnumEntries"].contains(owner) ? "set" : "put", [["java/util/List", "kotlin/enums/EnumEntries"].contains(owner) ? .int : any, any], any, receiver: receiver, arguments: [index, source], interface: true)
    }
    func indexedCompound(_ op: CompoundAssignOp, _ receiver: ExprID, _ indices: [ExprID], _ source: ExprID, _ id: ExprID) throws -> JVMValue? {
        guard indices.count == 1 else { throw fail("JVM indexing requires one index.", id) }
        var object = try requireValue(receiver)
        if let owner = try mappedIndexedJavaOwner(id) {
            object = try convert(object, to: .reference(owner, nullable: false))
        }
        let index = try requireValue(indices[0])
        try requireWritableArguments(receiver, at: id)
        if object.type.referenceName?.hasPrefix("[") != true && object.type.referenceName != "java/lang/StringBuilder" { try requireMutableCollection(receiver, at: id) }
        let type: JVMValueType
        if object.type.referenceName?.hasPrefix("[") == true { type = try arrayComponent(object.type) }
        else if let semantic = program.sema.bindings.exprType(for: receiver), case let .classType(t) = program.sema.types.kind(of: semantic), let arg = object.type.referenceName == "java/util/Map" ? t.args.last : t.args.first,
                case let .invariant(element) = arg { type = try program.type(object.type.referenceName == "java/util/Map" ? program.sema.types.withNullability(.nullable, for: element) : element) }
        else { type = try program.expressionType(source) }
        let left = try indexedRead(object, index: index, type: type), right = try compoundOperand(source, target: type)
        if terminated { return nil }
        guard try permitsCompound(left.type, right.type) else { throw fail("Unsupported JVM indexed compound assignment.", id) }
        let result = try value(left.type)
        let ops: [CompoundAssignOp: BinaryOp] = [.plusAssign: .add, .minusAssign: .subtract, .timesAssign: .multiply, .divAssign: .divide, .modAssign: .modulo]
        try compoundInstruction(ops[op]!, left, right, result); try indexedWrite(object, index: index, source: result)
        return arena.incrementDecrementReturnsValue(id) ? result : nil
    }
}

extension JVMFunctionBuilder {
    private func loopConventionCall(
        _ binding: CallBinding,
        receiver: JVMValue,
        resultType: JVMValueType,
        name: String,
        id: ExprID
    ) throws -> JVMValue? {
        let symbol = binding.chosenCallee
        let isExtension = program.extensionSymbols.contains(symbol)
            || context.jvmImports?.isExtension(symbol) == true

        if let reference = program.references[symbol] {
            let arguments: [JVMValue]
            if isExtension {
                guard let receiverType = reference.parameters.first else {
                    throw fail("JVM for-loop extension \(name)() has no receiver parameter.", id)
                }
                arguments = [try convert(receiver, to: receiverType)]
            } else {
                arguments = []
            }
            guard arguments.count == reference.parameters.count else {
                throw fail("JVM for-loop \(name)() argument count mismatch.", id)
            }
            let result = reference.result == .unit ? nil : try value(resultType)
            instructions.append(.call(reference, arguments, result))
            return result
        }

        guard let method = program.methods[symbol]
            ?? context.jvmImports?.method(for: symbol)
            ?? program.textLibraryMethods[symbol]?.method
        else {
            return nil
        }

        let arguments: [JVMValue]
        if isExtension {
            guard let receiverType = method.parameters.first else {
                throw fail("JVM for-loop extension \(name)() has no receiver parameter.", id)
            }
            arguments = [try convert(receiver, to: receiverType)]
        } else {
            arguments = []
        }
        guard arguments.count == method.parameters.count else {
            throw fail("JVM for-loop \(name)() argument count mismatch.", id)
        }

        let dispatchReceiver: JVMValue?
        if method.isStatic {
            dispatchReceiver = nil
        } else if isExtension {
            let implicitReceiver = binding.dispatchReceiverSymbol.flatMap { contextualReceivers[$0] }
                ?? thisValue
            guard let implicitReceiver else {
                throw fail("JVM for-loop member extension \(name)() has no dispatch receiver.", id)
            }
            dispatchReceiver = try convert(
                implicitReceiver,
                to: .reference(method.owner, nullable: false)
            )
        } else {
            dispatchReceiver = try convert(
                receiver,
                to: .reference(method.owner, nullable: false)
            )
        }

        let result = method.result == .unit ? nil : try value(resultType)
        instructions.append(.foreignCall(method, receiver: dispatchReceiver, arguments: arguments, result: result))
        return result
    }

    func makeIndexedValue(_ index: JVMValue, _ element: JVMValue, as type: JVMValueType) throws -> JVMValue {
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let indexedValue = try constructJDK("kotlin/collections/IndexedValue", parameters: [.int, object], arguments: [index, convert(element, to: object)])
        return try convert(indexedValue, to: type)
    }

    func checkWithIndexCounter(_ counter: JVMValue) throws {
        let negative = try value(.boolean)
        instructions.append(.binary(.lessThan, counter, try constant(.int(0), .int), negative))
        let valid = label()
        instructions.append(.jumpIfFalse(negative, valid))
        let message = try constant(.string("Index overflow has happened."), .string)
        let error = try constructJDK("java/lang/ArithmeticException", parameters: [.string], arguments: [message])
        instructions.append(.throwValue(error))
        mark(valid)
    }

    func incrementWithIndexCounter(_ counter: JVMValue) throws {
        let one = try constant(.int(1), .int), next = try value(.int)
        instructions.append(.binary(.add, counter, one, next))
        instructions.append(.copy(next, counter))
    }

    func sequenceLoop(
        _ name: InternedString,
        _ iterable: ExprID,
        _ body: ExprID,
        _ id: ExprID,
        destructuringNames: [InternedString?]? = nil,
        label loopLabel: InternedString? = nil
    ) throws {
        let withIndexReceiver: ExprID? = {
            guard case let .memberCall(receiver, callee, _, args, _) = arena.expr(iterable),
                  context.interner.resolve(callee) == "withIndex", args.isEmpty else { return nil }
            if let symbol = program.sema.bindings.callBinding(for: iterable)?.chosenCallee,
               let declaration = program.sema.symbols.symbol(symbol)?.declSite,
               context.sourceManager.origin(of: declaration.start.file) == .user {
                return nil
            }
            return receiver
        }()
        let source = try requireValue(withIndexReceiver ?? iterable)
        // An Iterator receiver is its own cursor: the stdlib Iterator<T>.iterator()
        // operator returns `this`, so Sema leaves iteratorCall nil for it.
        let loopBinding = program.sema.bindings.loopIterationBinding(for: id)
        let jvmIterableElementType: TypeID? = {
            guard let referenceName = source.type.referenceName,
                  ["java/lang/Iterable", "java/util/Collection", "java/util/List", "java/util/Set"]
                    .contains(referenceName),
                  let iterableType = program.sema.bindings.exprType(for: iterable)
            else {
                return nil
            }
            return TypeCheckHelpers().iterableElementType(
                for: iterableType,
                isRangeExpr: false,
                sema: program.sema,
                interner: context.interner
            )
        }()
        // Concrete JDK maps (LinkedHashMap, HashMap, TreeMap, ...) are not
        // java/lang/Iterable either, so they need the same entrySet loop,
        // unless Sema picked a user-declared iterator() operator for the loop.
        let usesUserIterator: Bool = {
            guard let iteratorCallee = loopBinding?.iteratorCall?.chosenCallee else { return false }
            return program.sema.symbols.symbol(iteratorCallee)?.fqName.first != context.interner.intern("kotlin")
        }()
        let iterableIsMap: Bool = {
            guard let mapSymbol = program.sema.symbols.lookup(fqName: ["kotlin", "collections", "Map"].map(context.interner.intern)),
                  let iterableType = program.sema.bindings.exprType(for: iterable)
            else { return false }
            return program.sema.types.isSubtype(iterableType, program.sema.types.make(.classType(ClassType(classSymbol: mapSymbol, args: [.star, .star]))))
        }()
        let isJDKMap: Bool = {
            guard !usesUserIterator, let referenceName = source.type.referenceName else { return false }
            return referenceName == "java/util/Map" || referenceName.hasPrefix("java/util/") && iterableIsMap
        }()
        if withIndexReceiver == nil, isJDKMap {
            try mapEntryLoop(name, source, body, id, destructuringNames: destructuringNames, label: loopLabel)
            return
        }
        let explicitElementType: TypeID? = {
            guard let semantic = program.sema.bindings.exprType(for: iterable),
                  case let .classType(type) = program.sema.types.kind(of: semantic),
                  let argument = type.args.first else { return nil }
            switch argument {
            case let .invariant(type), let .out(type), let .in(type): return type
            case .star: return nil
            }
        }()
        let semanticElementType = loopBinding?.elementType ?? explicitElementType ?? jvmIterableElementType
        let elementType: JVMValueType
        if withIndexReceiver != nil, let loopBinding { elementType = try program.type(loopBinding.elementType) }
        else if withIndexReceiver != nil,
                let semantic = program.sema.bindings.exprType(for: iterable),
                case let .classType(type) = program.sema.types.kind(of: semantic),
                let argument = type.args.first {
            switch argument {
            case let .invariant(type), let .out(type), let .in(type): elementType = try program.type(type)
            case .star: elementType = .reference("java/lang/Object", nullable: true)
            }
        }
        else if source.type.isCharSequence { elementType = .char }
        else if source.type.referenceName == "kotlin/ranges/IntRange" || source.type.referenceName == "kotlin/ranges/IntProgression" { elementType = .int }
        else if source.type.referenceName == "kotlin/ranges/LongRange" || source.type.referenceName == "kotlin/ranges/LongProgression" { elementType = .long }
        else if source.type.referenceName?.hasPrefix("[") == true { elementType = try arrayComponent(source.type) }
        // A map's first type argument is its key type, not the element type
        // produced by a user-declared iterator(); use Sema's next() type.
        else if usesUserIterator, iterableIsMap, let loopBinding { elementType = try program.type(loopBinding.elementType) }
        else if let semantic = program.sema.bindings.exprType(for: iterable), case let .classType(t) = program.sema.types.kind(of: semantic), let arg = t.args.first {
            switch arg {
            case let .invariant(t), let .out(t), let .in(t): elementType = try program.type(t)
            case .star: elementType = .reference("java/lang/Object", nullable: true)
            }
        } else if let loopBinding { elementType = try program.type(loopBinding.elementType) }
        else if let jvmIterableElementType { elementType = try program.type(jvmIterableElementType) }
        else if let iterableElementType = iterableElementTypeFromSemanticType(iterable) {
            elementType = try program.type(iterableElementType)
        }
        else { throw fail("JVM for requires an array or iterable collection.", id) }

        // A loop variable with an explicit declared type that is a reference
        // supertype of a primitive element (e.g. `for (x: Any in doubleArray)`)
        // must keep the boxed value in the local: reads convert the local to the
        // declared type, and boxing a primitive local on every read would break
        // referential identity (`x === x`). Box once per iteration instead.
        var loopStorageType = elementType
        var loopElementBoxType: JVMValueType?
        if destructuringNames == nil,
           let declaredType = program.sema.bindings.loopVariableType(for: id) {
            let declaredStorage = try localStorageType(declaredType)
            if elementType.referenceName == nil, declaredStorage.referenceName != nil {
                loopStorageType = declaredStorage
                loopElementBoxType = declaredStorage
            }
        }

        let indexedElementType: JVMValueType?
        if let withIndexReceiver {
            if source.type.isCharSequence { indexedElementType = .char }
            else if source.type.referenceName == "kotlin/ranges/IntRange" { indexedElementType = .int }
            else if source.type.referenceName?.hasPrefix("[") == true { indexedElementType = try arrayComponent(source.type) }
            else if let semantic = program.sema.bindings.exprType(for: withIndexReceiver),
                    case let .classType(type) = program.sema.types.kind(of: semantic),
                    let argument = type.args.first {
                switch argument {
                case let .invariant(type), let .out(type), let .in(type): indexedElementType = try program.type(type)
                case .star: indexedElementType = .reference("java/lang/Object", nullable: true)
                }
            } else { throw fail("JVM withIndex requires an iterable receiver.", id) }
        } else { indexedElementType = nil }

        let local = try value(loopStorageType), test = label(), advance = label(), exit = label()
        scopes.append([name: Local(value: local, mutable: false)]); defer { scopes.removeLast() }
        func emitBody() throws {
            if let destructuringNames {
                scopes.append([:])
                try destructuring(
                    id,
                    names: destructuringNames,
                    mutable: false,
                    object: local,
                    receiverType: semanticElementType
                )
            }
            defer { if destructuringNames != nil { scopes.removeLast() } }
            loops.append(LoopFrame(label: loopLabel, exit: exit, next: advance, allocationDepth: pendingAllocations.count))
            _ = try expression(body, discarded: true)
            loops.removeLast()
        }
        if source.type.referenceName?.hasPrefix("[") == true || source.type.isCharSequence {
            let index = try value(.int), withIndexCounter = indexedElementType == nil ? nil : try value(.int)
            let fixedSize = source.type.referenceName != "java/lang/String" && source.type.referenceName?.hasPrefix("[") != true ? nil : try textLength(source)
            instructions.append(.constant(.int(0), index))
            if let withIndexCounter { instructions.append(.constant(.int(0), withIndexCounter)) }
            mark(test)
            let size = try fixedSize ?? textLength(source)
            let check = try value(.boolean); instructions.append(.binary(.lessThan, index, size, check)); instructions.append(.jumpIfFalse(check, exit))
            let element = try indexedRead(source, index: index, type: indexedElementType ?? elementType)
            if let withIndexCounter {
                try checkWithIndexCounter(withIndexCounter)
                let item = try makeIndexedValue(withIndexCounter, element, as: elementType)
                instructions.append(.copy(item, local))
                try incrementWithIndexCounter(withIndexCounter)
            } else {
                let storedElement: JVMValue
                if let loopElementBoxType { storedElement = try convert(element, to: loopElementBoxType) }
                else { storedElement = element }
                instructions.append(.copy(storedElement, local))
            }
            try emitBody()
            mark(advance)
            let one = try constant(.int(1), .int)
            instructions.append(.binary(.add, index, one, index)); jump(test)
        } else {
            let iteratorType: JVMValueType = .reference("java/util/Iterator", nullable: false)
            let iterator: JVMValue
            if withIndexReceiver == nil,
               let loopBinding,
               let iteratorCall = loopBinding.iteratorCall,
               let resolved = try loopConventionCall(
                   iteratorCall,
                   receiver: source,
                   resultType: try program.type(loopBinding.iteratorType),
                   name: "iterator",
                   id: id
               ) {
                iterator = resolved
            } else if let loopBinding, loopBinding.iteratorCall == nil {
                iterator = try convert(source, to: iteratorType)
            } else {
                let iteratorOwner = loopBinding?.iteratorCall
                    .flatMap { program.sema.symbols.parentSymbol(for: $0.chosenCallee) }
                    .flatMap { try? program.className($0) }
                let sequenceSymbol = program.sema.symbols.lookupNominal(fqName: ["kotlin", "sequences", "Sequence"].map(context.interner.intern))
                func isSequence(_ type: TypeID, visited: Set<SymbolID>) -> Bool {
                    switch program.sema.types.kind(of: type) {
                    case let .typeParam(parameter):
                        guard !visited.contains(parameter.symbol) else { return false }
                        return program.sema.symbols.typeParameterUpperBounds(for: parameter.symbol).contains {
                            isSequence($0, visited: visited.union([parameter.symbol]))
                        }
                    case let .classType(classType):
                        return sequenceSymbol.map { program.sema.types.isNominalSubtypeSymbol(classType.classSymbol, of: $0) } == true
                    default: return false
                    }
                }
                let semanticSequence = program.sema.bindings.exprType(for: iterable).map { isSequence($0, visited: []) } == true
                let owner = iteratorOwner == "kotlin/sequences/Sequence" || semanticSequence ? "kotlin/sequences/Sequence" : "java/lang/Iterable"
                iterator = try jdkCall(owner, "iterator", [], iteratorType, receiver: source, interface: true)!
            }
            let withIndexCounter = indexedElementType == nil ? nil : try value(.int)
            if let withIndexCounter { instructions.append(.constant(.int(0), withIndexCounter)) }
            mark(test)
            let check: JVMValue
            if let loopBinding,
               let resolved = try loopConventionCall(
                   loopBinding.hasNextCall,
                   receiver: iterator,
                   resultType: .boolean,
                   name: "hasNext",
                   id: id
               ) {
                check = resolved
            } else {
                check = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
            }
            instructions.append(.jumpIfFalse(check, exit))
            if let withIndexCounter { try checkWithIndexCounter(withIndexCounter) }
            let next: JVMValue
            if let loopBinding,
               let resolved = try loopConventionCall(
                   loopBinding.nextCall,
                   receiver: iterator,
                   resultType: indexedElementType ?? elementType,
                   name: "next",
                   id: id
               ) {
                next = resolved
            } else {
                next = try jdkCall(
                    "java/util/Iterator",
                    "next",
                    [],
                    .reference("java/lang/Object", nullable: true),
                    receiver: iterator,
                    interface: true,
                    resolved: indexedElementType ?? elementType
                )!
            }
            if let withIndexCounter {
                let item = try makeIndexedValue(withIndexCounter, next, as: elementType)
                instructions.append(.copy(item, local))
                try incrementWithIndexCounter(withIndexCounter)
            } else {
                let storedNext: JVMValue
                if let loopElementBoxType { storedNext = try convert(next, to: loopElementBoxType) }
                else { storedNext = next }
                instructions.append(.copy(storedNext, local))
            }
            try emitBody()
            mark(advance); jump(test)
        }
        mark(exit)
    }

    private func iterableElementTypeFromSemanticType(_ iterable: ExprID) -> TypeID? {
        let interner = context.interner
        guard let semanticType = program.sema.bindings.exprType(for: iterable),
              case let .classType(classType) = program.sema.types.kind(
                  of: program.sema.types.makeNonNullable(semanticType)
              ),
              let iterableSymbol = program.sema.symbols.lookupNominal(fqName: [
                  interner.intern("kotlin"),
                  interner.intern("collections"),
                  interner.intern("Iterable"),
              ]),
              let iterableArguments = program.sema.types.liftedNominalSupertypeArgs(
                  from: classType,
                  to: iterableSymbol
              ),
              let elementArgument = iterableArguments.first
        else {
            return nil
        }

        switch elementArgument {
        case let .invariant(type), let .out(type), let .in(type):
            return type
        case .star:
            return program.sema.types.anyType
        }
    }
}
