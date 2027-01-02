import CompilerJVMABI
import Foundation

extension JVMProgramBuilder {
    struct CollectionMethod {
        let owner: String
        let name: String
        let parameters: [JVMValueType]
        let result: JVMValueType
        var mutating = false
        var readOnlyOnly = false
        var isAbstract = true
        var method: JVMForeignMethod {
            JVMForeignMethod(owner: owner, name: name, descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + result.descriptor, parameters: parameters, result: result, isStatic: false, isInterface: true, isAbstract: isAbstract)
        }
    }

    static func collectionMethods(_ owner: String) -> [CollectionMethod] {
        let object = JVMValueType.reference("java/lang/Object", nullable: true)
        let collection = JVMValueType.reference("java/util/Collection", nullable: false)
        let iterator = JVMValueType.reference("java/util/Iterator", nullable: false)
        func method(_ name: String, _ parameters: [JVMValueType], _ result: JVMValueType, mutating: Bool = false, readOnlyOnly: Bool = false, isAbstract: Bool = true) -> CollectionMethod {
            CollectionMethod(owner: owner, name: name, parameters: parameters, result: result, mutating: mutating, readOnlyOnly: readOnlyOnly, isAbstract: isAbstract)
        }
        if owner == "java/util/Iterator" {
            return [method("hasNext", [], .boolean), method("next", [], object), method("remove", [], .unit, mutating: true)]
        }
        if owner == "java/lang/Iterable" {
            return [
                method("iterator", [], iterator),
                method("spliterator", [], .reference("java/util/Spliterator", nullable: false), isAbstract: false),
            ]
        }
        if owner == "java/util/ListIterator" {
            return [
                method("hasPrevious", [], .boolean), method("previous", [], object),
                method("nextIndex", [], .int), method("previousIndex", [], .int),
                method("add", [object], .unit, mutating: true), method("set", [object], .unit, mutating: true),
                method("remove", [], .unit, mutating: true),
            ]
        }
        if owner == "java/util/Map" {
            let function = JVMValueType.reference("java/util/function/Function", nullable: false)
            let binary = JVMValueType.reference("java/util/function/BiFunction", nullable: false)
            let defaults = [
                method("getOrDefault", [object, object], object, isAbstract: false),
                method("replaceAll", [binary], .unit, mutating: true, readOnlyOnly: true),
                method("putIfAbsent", [object, object], object, mutating: true, readOnlyOnly: true),
                method("remove", [object, object], .boolean, mutating: true, readOnlyOnly: true),
                method("replace", [object, object], object, mutating: true, readOnlyOnly: true),
                method("replace", [object, object, object], .boolean, mutating: true, readOnlyOnly: true),
                method("computeIfAbsent", [object, function], object, mutating: true, readOnlyOnly: true),
                method("computeIfPresent", [object, binary], object, mutating: true, readOnlyOnly: true),
                method("compute", [object, binary], object, mutating: true, readOnlyOnly: true),
                method("merge", [object, object, binary], object, mutating: true, readOnlyOnly: true),
            ]
            return defaults + [method("size", [], .int), method("isEmpty", [], .boolean), method("containsKey", [object], .boolean), method("containsValue", [object], .boolean), method("get", [object], object), method("keySet", [], .reference("java/util/Set", nullable: false)), method("values", [], collection), method("entrySet", [], .reference("java/util/Set", nullable: false)), method("put", [object, object], object, mutating: true), method("remove", [object], object, mutating: true), method("putAll", [.reference("java/util/Map", nullable: false)], .unit, mutating: true), method("clear", [], .unit, mutating: true)]
        }
        var methods = [method("size", [], .int), method("isEmpty", [], .boolean), method("contains", [object], .boolean), method("containsAll", [collection], .boolean), method("iterator", [], iterator), method("toArray", [], .reference("[Ljava/lang/Object;", nullable: false)), method("toArray", [.reference("[Ljava/lang/Object;", nullable: false)], .reference("[Ljava/lang/Object;", nullable: false)), method("add", [object], .boolean, mutating: true), method("remove", [object], .boolean, mutating: true), method("addAll", [collection], .boolean, mutating: true), method("removeAll", [collection], .boolean, mutating: true), method("retainAll", [collection], .boolean, mutating: true), method("clear", [], .unit, mutating: true)]
        if owner == "java/util/Collection" {
            let stream = JVMValueType.reference("java/util/stream/Stream", nullable: false)
            methods += [
                method("stream", [], stream, isAbstract: false),
                method("parallelStream", [], stream, isAbstract: false),
            ]
        }
        if owner == "java/util/List" {
            methods += [
                method("replaceAll", [.reference("java/util/function/UnaryOperator", nullable: false)], .unit, mutating: true, readOnlyOnly: true),
                method("sort", [.reference("java/util/Comparator", nullable: true)], .unit, mutating: true, readOnlyOnly: true),
                method("addFirst", [object], .unit, mutating: true, readOnlyOnly: true),
                method("addLast", [object], .unit, mutating: true, readOnlyOnly: true),
                method("removeFirst", [], object, mutating: true, readOnlyOnly: true),
                method("removeLast", [], object, mutating: true, readOnlyOnly: true),
            ]
            methods += [method("get", [.int], object), method("indexOf", [object], .int), method("lastIndexOf", [object], .int), method("listIterator", [], .reference("java/util/ListIterator", nullable: false)), method("listIterator", [.int], .reference("java/util/ListIterator", nullable: false)), method("subList", [.int, .int], .reference("java/util/List", nullable: false)), method("set", [.int, object], object, mutating: true), method("add", [.int, object], .unit, mutating: true), method("addAll", [.int, collection], .boolean, mutating: true), method("remove", [.int], object, mutating: true)]
        }
        return methods
    }

    func collectionPropertyGetter(_ plan: JVMClassPlan, name: String) -> String? {
        func subtype(_ nominal: String) -> Bool {
            sema.symbols.lookup(fqName: ["kotlin", "collections", nominal].map(context.interner.intern)).map {
                sema.types.isNominalSubtypeSymbol(plan.symbol, of: $0)
            } == true
        }
        if name == "size", !subtype("AbstractSet"), !subtype("AbstractList"),
           subtype("Collection") || (!context.options.stdlibOnly && subtype("Map")) {
            // The ordinary Kotlin getter is the override point when a real
            // inherited final Java size bridge already delegates to it.
            // Do not shadow that bridge with a second mapped getter.
            if inheritsFinalCollectionSizeBridge(plan.symbol) { return nil }
            return "size"
        }
        if !context.options.stdlibOnly, subtype("Map") { return ["keys": "keySet", "values": "values", "entries": "entrySet"][name] }
        return nil
    }

    private func inheritsFinalCollectionSizeBridge(_ owner: SymbolID) -> Bool {
        guard !context.options.stdlibOnly, let imports = context.jvmImports else { return false }
        let symbols = sema.symbols
        var visited: Set<SymbolID> = [owner]
        var visitedClassfiles: Set<String> = []
        var semantic = symbols.directSupertypes(for: owner)
        var physical: [String] = []
        func declaresFinalBridge(_ info: JVMClassInfo) -> Bool {
            func isFinalSize(_ method: JVMForeignMethod) -> Bool {
                method.owner == info.name && method.name == "size" && method.descriptor == "()I"
                    && !method.isStatic && method.isFinal && !method.isPackagePrivate
                    && !method.isHiddenByDeprecation
            }
            // Official Kotlin marks the bridge ACC_BRIDGE; an owned producer
            // may emit the same final dispatch contract as an ordinary method.
            let bridge = info.bridgeMethods.contains(where: isFinalSize)
                || info.methods.contains(where: isFinalSize)
            let getter = info.methods.contains {
                $0.owner == info.name && $0.name == "getSize" && $0.descriptor == "()I"
                    && !$0.isStatic && !$0.isFinal && !$0.isPackagePrivate
            }
            return bridge && getter
        }
        while let parent = semantic.popLast() {
            guard visited.insert(parent).inserted, let nominal = symbols.symbol(parent),
                  nominal.kind == .class else { continue }
            if let name = try? className(parent) { physical.append(name) }
            semantic.append(contentsOf: symbols.directSupertypes(for: parent))
        }
        while let name = physical.popLast() {
            guard visitedClassfiles.insert(name).inserted,
                  let info = imports.hierarchyClassInfo(name), !info.isInterface else { continue }
            if declaresFinalBridge(info) { return true }
            if let superclass = info.superclass { physical.append(superclass) }
        }
        return false
    }

    func prepareCollectionInterfaces() throws {
        for symbol in sema.symbols.allSymbols() {
            guard let parent = sema.symbols.parentSymbol(for: symbol.id), let source = try? className(parent), source.hasPrefix("kotlin/collections/"), let owner = JVMClasspathIndex.collectionNames[String(source.split(separator: "/").last!)] else { continue }
            // The producer still erases an actual Kotlin Map to java.util.Map.
            // Reuse the existing JDK property contract instead of synthesizing
            // a Kotlin-style getter on that erased platform interface.
            if context.options.stdlibOnly, owner != "java/util/Map" || symbol.kind != .property { continue }
            let name = context.interner.resolve(symbol.name)
            let contract = Self.collectionMethods(owner)
            if symbol.kind == .function, let signature = sema.symbols.functionSignature(for: symbol.id) {
                let actual = name == "removeAt" ? "remove" : name == "set" && owner == "java/util/Map" ? "put" : name
                if let target = contract.first(where: { $0.name == actual && $0.parameters.count == signature.parameterTypes.count && (name != "removeAt" || $0.parameters == [.int]) && (name != "remove" || $0.parameters != [.int]) }) {
                    collectionInterfaceMethods[symbol.id] = target.method
                }
            } else if symbol.kind == .property {
                let actual = name == "keys" ? "keySet" : name == "entries" ? "entrySet" : name
                if let target = contract.first(where: { $0.name == actual && $0.parameters.isEmpty }) {
                    properties[symbol.id] = JVMProperty(name: name, type: target.result, getter: target.method, setter: nil, field: nil, modifiers: [.abstract])
                    collectionInterfaceMethods[SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: symbol.id)] = target.method
                }
            }
        }
    }

    /// A source-free override can model a concrete implementation inherited
    /// from the Java collection base while its erased JVM declaration lives on
    /// the mapped interface. Resolve that actual semantic override contract,
    /// not the receiver's binary class spelling.
    func inheritedCollectionInterfaceMethod(_ symbolID: SymbolID) -> JVMForeignMethod? {
        let symbols = sema.symbols
        guard !context.options.stdlibOnly,
              let symbol = symbols.symbol(symbolID), symbol.kind == .function,
              symbol.declSite == nil,
              symbol.flags.contains([.synthetic, .overrideMember]),
              !symbol.flags.contains(.memberExtension),
              let owner = symbols.parentSymbol(for: symbolID),
              methods[symbolID] == nil,
              context.jvmImports?.method(for: symbolID) == nil,
              textLibraryMethods[symbolID] == nil
        else { return nil }

        var visited: Set<SymbolID> = [owner]
        var level = symbols.directSupertypes(for: owner)
        while !level.isEmpty {
            var next: [SymbolID] = []
            var matches: [JVMForeignMethod] = []
            for ancestor in level where visited.insert(ancestor).inserted {
                guard let nominal = symbols.symbol(ancestor) else { continue }
                if nominal.kind == .interface {
                    for candidate in symbols.lookupAll(fqName: nominal.fqName + [symbol.name]) {
                        guard symbols.parentSymbol(for: candidate) == ancestor,
                              let method = collectionInterfaceMethods[candidate],
                              method.isInterface, !method.isStatic,
                              DataFlowSemaPhase.overrideFunctionSignatureMatches(
                                  childMember: symbolID, parentMember: candidate, childOwner: owner,
                                  symbols: symbols, types: sema.types
                              )
                        else { continue }
                        matches.append(method)
                    }
                }
                next.append(contentsOf: symbols.directSupertypes(for: ancestor))
            }
            // Equally near declarations are usable only when their physical
            // owner and full descriptor agree; never choose an overload by
            // name or arity alone.
            if let first = matches.first {
                return matches.allSatisfy {
                    $0.owner == first.owner && $0.name == first.name && $0.descriptor == first.descriptor
                } ? first : nil
            }
            level = next
        }
        return nil
    }

    func prepareCollectionDelegationMarkers() throws {
        for plan in classes.values where !plan.delegateFields.isEmpty {
            var visited: Set<SymbolID> = []
            func visit(_ symbol: SymbolID) throws {
                guard visited.insert(symbol).inserted else { return }
                let source = try className(symbol)
                if source.hasPrefix("kotlin/collections/"), JVMClasspathIndex.builtinName(source) != nil {
                    let name = String(source.split(separator: "/").last!)
                    let marker = name.hasPrefix("Mutable") ? "K" + name : "KMappedMarker"
                    let binary = "kotlin/jvm/internal/markers/" + marker
                    if !plan.interfaces.contains(binary) { plan.interfaces.append(binary) }
                }
                for parent in sema.symbols.directSupertypes(for: symbol) { try visit(parent) }
            }
            for interface in sema.symbols.delegatedInterfaces(forClass: plan.symbol) { try visit(interface) }
            var names: Set<String> = []
            plan.interfaces = plan.interfaces.filter { names.insert($0).inserted }
        }
    }

    func collectionPropertyAliases(_ plan: JVMClassPlan, existing: [JVMFunction]) throws -> [JVMFunction] {
        let properties = plan.properties.map { $0.2 } + plan.delegatedProperties.map { $0.0 }
        guard !properties.isEmpty else { return [] }
        let aliases = try LeanJVMCollectionPropertyAliases.plan(
            owner: plan.name,
            stdlibOnly: context.options.stdlibOnly,
            hasDelegate: !plan.delegateFields.isEmpty,
            existing: existing.map { ($0.reference.name, $0.reference.descriptor) },
            getters: properties.map { ($0.getter.name, $0.getter.descriptor) }
        )
        return try zip(properties, aliases.names).compactMap { property, name in
            guard let name else { return nil }
            let target = property.getter
            let b = try nominalBuilder(plan, name: name, result: target.result)
            let result = try b.value(target.result)
            b.instructions.append(.foreignCall(target, receiver: b.thisValue!, arguments: [], result: result))
            b.instructions.append(.returnValue(result))
            var function = b.finish()
            function.access = aliases.access
            function.isMetadataHidden = true
            function.genericSignature = "()" + (property.genericSignature ?? property.type.descriptor).replacingOccurrences(of: "+", with: "")
            return function
        }
    }

    func collectionDelegationMethods(_ plan: JVMClassPlan, existing: [JVMFunction]) throws -> [JVMFunction] {
        var entries: [(candidate: LeanJVMCollectionDelegation.Candidate, field: JVMField)] = []
        for (symbol, _, field) in plan.delegateFields {
            guard let semantic = sema.symbols.propertyType(for: symbol), case let .classType(type) = sema.types.kind(of: semantic), let source = try? className(type.classSymbol), source.hasPrefix("kotlin/collections/"), let owner = JVMClasspathIndex.builtinName(source) else { continue }
            let isMutable = source.split(separator: "/").last!.hasPrefix("Mutable")
            for contract in Self.collectionMethods(owner) {
                let candidate = LeanJVMCollectionDelegation.Candidate(
                    target: contract.method, isMutable: isMutable,
                    isMutating: contract.mutating, isReadOnlyOnly: contract.readOnlyOnly
                )
                entries.append((candidate, field))
            }
        }
        guard !entries.isEmpty else { return [] }
        let actions = LeanJVMCollectionDelegation.actions(existing: existing.map { ($0.reference.name, $0.reference.descriptor) }, candidates: entries.map(\.candidate))
        var functions: [JVMFunction] = []
        for ((candidate, field), action) in zip(entries, actions) {
            guard let action else { continue }
            let target = candidate.target
            let b = try nominalBuilder(plan, name: target.name, parameters: target.parameters, result: target.result)
            switch action {
            case .unsupported:
                let message = try b.constant(.string("Operation is not supported for read-only collection"), .string)
                let error = try b.constructJDK("java/lang/UnsupportedOperationException", parameters: [.string], arguments: [message])
                b.instructions.append(.throwValue(error))
            case .arrayHelper, .typedArrayHelper:
                let parameters = [JVMValueType.reference("java/util/Collection", nullable: false)] + target.parameters
                let helper = JVMForeignMethod(owner: "kotlin/jvm/internal/CollectionToArray", name: "toArray", descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + target.result.descriptor, parameters: parameters, result: target.result, isStatic: true, isInterface: false, isAbstract: false)
                let result = try b.value(target.result)
                b.instructions.append(.foreignCall(helper, receiver: nil, arguments: [b.thisValue!] + Array(b.locals.dropFirst().prefix(target.parameters.count)), result: result))
                b.instructions.append(.returnValue(result))
            case .forward:
                let delegate = try b.value(field.type); b.instructions.append(.getField(field, b.thisValue!, delegate))
                let result = target.result == .unit ? nil : try b.value(target.result)
                b.instructions.append(.foreignCall(target, receiver: delegate, arguments: Array(b.locals.dropFirst().prefix(target.parameters.count)), result: result))
                b.instructions.append(.returnValue(result))
            }
            var function = b.finish(); function.access = 1; function.isMetadataHidden = true
            if action == .typedArrayHelper {
                function.parameterNames = ["array"]
                function.genericSignature = "<T:Ljava/lang/Object;>([TT;)[TT;"
            }
            if action == .unsupported { function.checksParameters = false }
            functions.append(function)
        }
        return functions
    }
}
