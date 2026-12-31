import Foundation

extension JVMClasspathIndex {
    static func callableReferenceSupertype(_ type: ClassType, sema: SemaModule, ctx: CompilationContext) throws -> ClassType? {
        guard let base = sema.types.kFunctionInterfaceSymbol, type.classSymbol != base,
              let symbol = sema.symbols.symbol(type.classSymbol), symbol.kind == .interface,
              let site = symbol.declSite, ctx.jvmStdlibDeclarationFiles.contains(site.start.file) else { return nil }
        let parents = sema.types.directNominalSupertypes(for: type.classSymbol)
        guard parents.contains(base),
              let arity = JVMStdlibCatalog.callableReferenceArity(symbol.fqName.map(ctx.interner.resolve).joined(separator: "/")) else { return nil }
        let name = ctx.interner.resolve(symbol.name)
        guard type.args.count == arity + 1 else {
            throw JVMFrontendError(message: "\(name) requires \(arity + 1) type arguments, got \(type.args.count).")
        }
        guard let function = sema.types.functionNInterfaceSymbols[arity], parents.contains(function),
              let args = sema.types.liftedNominalSupertypeArgs(from: type, to: base), args.count == 1 else {
            throw JVMFrontendError(message: "Invalid callable reference supertypes for " + name)
        }
        return sema.types.classType(for: base, arguments: args, nullability: type.nullability)
    }

    static let wrappers: [String: String] = ["Int": "Integer", "Long": "Long", "Float": "Float", "Double": "Double", "Boolean": "Boolean", "Byte": "Byte", "Short": "Short", "Char": "Character"]
    static let primitiveArrays = LeanJVMJavaToKotlinClassMap.shared.primitiveArrayElements
    static let collectionNames = ["Iterable": "java/lang/Iterable", "MutableIterable": "java/lang/Iterable", "Iterator": "java/util/Iterator", "MutableIterator": "java/util/Iterator", "ListIterator": "java/util/ListIterator", "MutableListIterator": "java/util/ListIterator", "Collection": "java/util/Collection", "MutableCollection": "java/util/Collection", "List": "java/util/List", "MutableList": "java/util/List", "Set": "java/util/Set", "MutableSet": "java/util/Set", "Map": "java/util/Map", "MutableMap": "java/util/Map"]
    static let exceptionNames = Set(LeanJVMJavaToKotlinClassMap.shared.javaLangExceptions.map { String($0.dropFirst("java/lang/".count)) })
    static func builtinName(_ name: String) -> String? {
        if name == "kotlin/TypeCastException" { return name }
        if name == "java/util/MapEntry" { return "java/util/Map$Entry" }
        if ["java/io/InputStream", "java/io/Reader", "java/io/InputStreamReader"].contains(name) { return name }
        if ["java/util/AbstractCollection", "java/util/RandomAccess", "java/util/AbstractList", "java/util/AbstractSet", "java/util/AbstractMap", "java/util/ListIterator"].contains(name) { return name }
        if name == "kotlin/collections/AbstractList" || name == "kotlin/collections/AbstractSet" { return name }
        if ["kotlin/Function", "kotlin/Lazy", "kotlin/LazyThreadSafetyMode", "kotlin/reflect/KProperty", "kotlin/reflect/KMutableProperty", "kotlin/NotImplementedError", "kotlin/UninitializedPropertyAccessException", "kotlin/properties/ReadOnlyProperty", "kotlin/properties/ReadWriteProperty", "kotlin/properties/PropertyDelegateProvider", "kotlin/properties/Delegates"].contains(name) { return name }
        if name.hasPrefix("kotlin/reflect/") || ["java/lang/Class", "java/lang/Void", "java/lang/reflect/Field"].contains(name) { return name }
        if ["java/util/NoSuchElementException", "java/util/Locale", "java/lang/StackTraceElement", "java/lang/IllegalAccessException", "java/lang/StringIndexOutOfBoundsException", "java/lang/reflect/Method", "java/lang/reflect/InvocationHandler", "java/nio/charset/Charset"].contains(name) { return name }
        if name == "kotlin/String$Companion" { return "kotlin/jvm/internal/StringCompanionObject" }
        if name == "kotlin/Float$Companion" { return "kotlin/jvm/internal/FloatCompanionObject" }
        if name == "kotlin/Double$Companion" { return "kotlin/jvm/internal/DoubleCompanionObject" }
        if name == "kotlin/Annotation" { return "java/lang/annotation/Annotation" }
        if name == "kotlin/annotation/AnnotationTarget" || name == "kotlin/annotation/AnnotationRetention" { return name }
        if name == "kotlin/Enum" { return "java/lang/Enum" }
        if name == "kotlin/enums/EnumEntries" { return "kotlin/enums/EnumEntries" }
        if ["kotlin/collections/IntIterator", "kotlin/collections/CharIterator", "kotlin/collections/IndexedValue", "java/util/ArrayList"].contains(name) { return name }
        if ["kotlin/collections/Map$Entry", "kotlin/collections/MutableMap$MutableEntry"].contains(name) { return "java/util/Map$Entry" }
        if name == "kotlin/Result" { return "java/lang/Object" }
        if ["kotlin/coroutines/Continuation", "kotlin/coroutines/CoroutineContext", "kotlin/coroutines/CoroutineContext$Key",
            "kotlin/coroutines/CoroutineContext$Element", "kotlin/coroutines/EmptyCoroutineContext"].contains(name) { return name }
        if name == "kotlin/text/StringBuilder" { return "java/lang/StringBuilder" }
        if name == "kotlin/text/Appendable" { return "java/lang/Appendable" }
        if ["kotlin/text/Regex", "kotlin/text/Regex$Companion", "kotlin/text/RegexOption", "kotlin/text/MatchResult", "kotlin/text/MatchResult$Destructured", "kotlin/text/MatchGroup", "kotlin/text/MatchGroupCollection", "kotlin/ranges/IntRange", "kotlin/ranges/LongRange", "kotlin/ranges/CharRange", "kotlin/sequences/Sequence", "kotlin/sequences/SequenceScope"].contains(name) { return name }
        if name == "kotlin/NoSuchElementException" { return "java/util/NoSuchElementException" }
        if name == "kotlin/CharSequence" { return "java/lang/CharSequence" }
        if name == "kotlin/Number" { return "java/lang/Number" }
        if name == "kotlin/Pair" || name == "kotlin/Triple" || name == "java/io/Serializable" { return name }
        if name == "kotlin/Comparator" { return "java/util/Comparator" }
        if name == "kotlin/Comparable" { return "java/lang/Comparable" }
        // KUU-3537: kotlin.Cloneable is a typealias for java.lang.Cloneable on
        // the JVM — real array types ([I, [Ljava/lang/Object;, ...) implement it.
        if name == "kotlin/Cloneable" { return "java/lang/Cloneable" }
        if name.hasPrefix("kotlin/collections/"), let mapped = collectionNames[String(name.split(separator: "/").last!)] { return mapped }
        if name.hasPrefix("kotlin/"), exceptionNames.contains(String(name.dropFirst(7))) { return "java/lang/" + name.dropFirst(7) }
        if ["kotlin/concurrent/atomics/AtomicIntArray", "kotlin/concurrent/AtomicIntArray"].contains(name) { return "java/util/concurrent/atomic/AtomicIntegerArray" }
        if ["kotlin/concurrent/atomics/AtomicLongArray", "kotlin/concurrent/AtomicLongArray"].contains(name) { return "java/util/concurrent/atomic/AtomicLongArray" }
        if ["kotlin/concurrent/atomics/AtomicArray", "kotlin/concurrent/AtomicArray"].contains(name) { return "java/util/concurrent/atomic/AtomicReferenceArray" }
        return nil
    }
    /// Recover a nominal box only when an erased Object carrier and the
    /// actual imported box/unbox methods prove that carrier's representation.
    /// Semantic specialization remains demand-driven after the carrier gate.
    static func nominalBoxForErasedObject(
        _ semantic: @autoclosure () -> TypeID, carrier: JVMValueType,
        sema: SemaModule, ctx: CompilationContext
    ) -> JVMValueType? {
        guard !ctx.options.stdlibOnly, carrier.referenceName == "java/lang/Object",
              case let .classType(nominal) = sema.types.kind(of: semantic()),
              nominal.nullability == .nonNull,
              let symbol = sema.symbols.symbol(nominal.classSymbol) else { return nil }
        let name = binaryName(symbol.id, sema: sema, ctx: ctx)
        let boxed: JVMValueType = .reference(name, nullable: false)
        guard boxed.descriptor != carrier.descriptor,
              ctx.jvmImports?.importedValueCarrier(for: boxed)?.descriptor == carrier.descriptor else { return nil }
        return boxed
    }

    static func argumentType(_ arg: TypeArg, sema: SemaModule, ctx: CompilationContext) throws -> JVMValueType {
        switch arg {
        case let .invariant(t), let .out(t):
            let value = try type(t, sema: sema, ctx: ctx)
            if value == .unit { return .reference("kotlin/Unit", nullable: false) }
            return value.boxedCarrier
        case .in, .star: return .reference("java/lang/Object", nullable: true)
        }
    }
}

extension JVMProgramBuilder {
    func varargComponentType(_ id: TypeID) throws -> JVMValueType {
        let component = try parameterType(id)
        if case .typeParam = sema.types.kind(of: id) { return component.boxedCarrier }
        return component
    }

    /// The physical Compose callback is the logical function followed by the
    /// existing hidden composer inputs. Only root, non-null, ordinary
    /// callbacks with a known final result have a supported signature plan.
    func composeCallbackCarrier(_ id: TypeID) -> (arity: Int, carrier: JVMValueType)? {
        guard case let .functionType(type) = sema.types.kind(of: id),
              type.nullability == .nonNull, !type.isSuspend, type.contextReceivers.isEmpty,
              argumentIsDefinitelyFinal(type.returnType) else { return nil }
        let logicalArity = type.params.count + (type.receiver == nil ? 0 : 1)
        guard logicalArity <= 20 else { return nil }
        let arity = logicalArity + JVMCompose.suffix.count
        return (arity, .reference("kotlin/jvm/functions/Function" + String(arity), nullable: false))
    }

    private func declarationSignatureType(_ type: TypeID) -> TypeID {
        guard sema.types.containsCapturedTypes(type) else { return type }
        return sema.types.approximatingCapturedTypes(in: type)
    }

    func kotlinType(_ typeID: TypeID) throws -> JVMKotlinType {
        let id = declarationSignatureType(typeID)
        if sema.types.nullability(of: id) == .platformType {
            return .flexible(try kotlinType(sema.types.withNullability(.nonNull, for: id)), try kotlinType(sema.types.withNullability(.nullable, for: id)))
        }
        if case let .intersection(parts) = sema.types.kind(of: id),
           parts.count == 2,
           parts.contains(where: { sema.types.kind(of: $0) == .any(.nonNull) }),
           let typeParameter = parts.first(where: {
               if case .typeParam = sema.types.kind(of: $0) { return true }
               return false
           }),
           case let .typeParam(parameter) = sema.types.kind(of: typeParameter) {
            return .parameter(Int(parameter.symbol.rawValue), nullable: false, definitelyNotNull: true)
        }
        func named(_ name: String, _ nullable: Bool = false) -> JVMKotlinType { .named(name, [], nullable: nullable) }
        switch sema.types.kind(of: id) {
        case let .functionType(f):
            _ = try type(id)
            return .function(try f.params.map(kotlinType), try kotlinType(f.returnType), receiver: try f.receiver.map(kotlinType), nullable: f.nullability != .nonNull, isSuspend: f.isSuspend, context: try f.contextReceivers.map(kotlinType))
        case .unit: return named("kotlin/Unit")
        case .nullableUnit: return named("kotlin/Unit", true)
        case let .nothing(nullability): return named("kotlin/Nothing", nullability == .nullable)
        case let .primitive(p, n): return named("kotlin/" + p.kotlinName, n != .nonNull)
        case let .stringStruct(n): return named("kotlin/String", n != .nonNull)
        case let .any(n): return named("kotlin/Any", n != .nonNull)
        case let .kClassType(t): return .named("kotlin/reflect/KClass", [JVMKotlinTypeArgument(type: try kotlinType(t.argument), variance: 2)], nullable: t.nullability != .nonNull)
        case let .typeParam(t): return .parameter(Int(t.symbol.rawValue), nullable: t.nullability == .nullable, definitelyNotNull: false)
        case let .classType(t):
            let name = try className(t.classSymbol)
            return .named(name, try t.args.map(kotlinArgument), nullable: t.nullability != .nonNull)
        default: throw JVMFrontendError(message: "Unsupported JVM generic metadata type.")
        }
    }
    func kotlinArgument(_ arg: TypeArg) throws -> JVMKotlinTypeArgument {
        switch arg {
        case let .invariant(t): return JVMKotlinTypeArgument(type: try kotlinType(t), variance: 2)
        case let .in(t): return JVMKotlinTypeArgument(type: try kotlinType(t), variance: 0)
        case let .out(t): return JVMKotlinTypeArgument(type: try kotlinType(t), variance: 1)
        case .star: return JVMKotlinTypeArgument(type: nil, variance: 3)
        }
    }
    func signatureType(
        _ typeID: TypeID, boxed: Bool = false, parameterPosition: Bool = false,
        boxedGenericArgument: Bool = false,
        sourceType: TypeRefID? = nil, sourceFile: ASTFile? = nil,
        suppressWildcards: Bool = false, unsuppressWildcards: Bool = false,
        composableCallbackCarrier: JVMValueType? = nil
    ) throws -> String {
        let id = declarationSignatureType(typeID)
        var source = sourceType
        var suppress = suppressWildcards
        var unsuppress = unsuppressWildcards
        while let ref = source, case let .annotated(base, annotations) = ast.arena.typeRef(ref) {
            if let value = wildcardSuppression(annotations, in: sourceFile) {
                suppress = value
                unsuppress = !value
            }
            source = base
        }
        let useWildcards = (parameterPosition || unsuppress) && !suppress
        if composableCallbackCarrier != nil, composeCallbackCarrier(id)?.carrier != composableCallbackCarrier {
            throw JVMFrontendError(message: "Unsupported JVM @Composable parameter signature.")
        }
        switch sema.types.kind(of: id) {
        case let .functionType(f):
            let name = try composableCallbackCarrier?.referenceName ?? type(id).referenceName!
            let params = f.contextReceivers + [f.receiver].compactMap { $0 } + f.params
            let sourceParameters: [TypeRefID]
            let sourceResult: TypeRefID?
            if let source,
               case let .functionType(contexts, receiver, parameters, result, _, _) = ast.arena.typeRef(source) {
                sourceParameters = contexts + [receiver].compactMap { $0 } + parameters
                sourceResult = result
            } else {
                sourceParameters = []
                sourceResult = nil
            }
            func argument(_ type: TypeID, source: TypeRefID? = nil) throws -> String {
                if case .unit = sema.types.kind(of: type) { return "Lkotlin/Unit;" }
                return try signatureType(type, boxed: true, boxedGenericArgument: true, sourceType: source, sourceFile: sourceFile)
            }
            func wildcard(_ prefix: String, for source: TypeRefID?, allowImplicit: Bool = true) -> String {
                var ref = source
                while let id = ref, case let .annotated(base, annotations) = ast.arena.typeRef(id) {
                    if let suppression = wildcardSuppression(annotations, in: sourceFile) {
                        return suppression ? "" : prefix
                    }
                    if wildcardForcing(annotations, in: sourceFile) == true { return prefix }
                    ref = base
                }
                return useWildcards && allowImplicit ? prefix : ""
            }
            var parameterSignatures = try params.enumerated().map { index, type in
                let source = sourceParameters.indices.contains(index) ? sourceParameters[index] : nil
                return wildcard("-", for: source) + (try argument(type, source: source))
            }.joined()
            if composableCallbackCarrier != nil {
                // These are physical inputs, not part of the logical Kotlin
                // callback type or source parameter annotation list.
                parameterSignatures += JVMCompose.suffix.map {
                    (useWildcards ? "-" : "") + $0.boxedCarrier.descriptor
                }.joined()
            }
            let result = try argument(f.returnType, source: sourceResult)
            let resultSignature = f.isSuspend
                ? "-Lkotlin/coroutines/Continuation<-" + result + ">;Ljava/lang/Object;"
                : wildcard("+", for: sourceResult, allowImplicit: composableCallbackCarrier == nil) + result
            return "L" + name + "<" + parameterSignatures + resultSignature + ">;"
        case let .kClassType(t): return "Lkotlin/reflect/KClass<" + (try signatureType(t.argument, boxed: true, boxedGenericArgument: true)) + ">;"
        case let .typeParam(t): return "T" + context.interner.resolve(sema.symbols.symbol(t.symbol)!.name) + ";"
        case let .classType(t):
            if let base = try JVMClasspathIndex.callableReferenceSupertype(t, sema: sema, ctx: context) {
                return try signatureType(sema.types.make(.classType(base)), boxed: boxed, parameterPosition: parameterPosition,
                                         boxedGenericArgument: boxedGenericArgument, sourceFile: sourceFile,
                                         suppressWildcards: suppress, unsuppressWildcards: unsuppress)
            }
            let binaryName = try className(t.classSymbol)
            if usesLegacyDurationLongMapping(),
               binaryName == "kotlin/time/Duration", sema.types.nullability(of: id) == .nonNull {
                return boxed ? "Lkotlin/time/Duration;" : "J"
            }
            let sourceArguments: [TypeArgRef]
            if let source,
               let namedType = ast.arena.typeRef(source)?.namedType,
               let args = namedType.segments.last?.args,
               args.count == t.args.count
            {
                sourceArguments = args
            } else {
                sourceArguments = []
            }

            func sourceArgument(_ index: Int) -> TypeRefID? {
                guard sourceArguments.indices.contains(index) else { return nil }
                switch sourceArguments[index] {
                case let .invariant(id), let .out(id), let .in(id): return id
                case .star: return nil
                }
            }

            // Result's direct/array carrier remains Object. A generic
            // Signature argument instead describes the nominal boxed type;
            // reuse the ordinary argument/variance rendering below.
            let resultCarrier = binaryName == "kotlin/Result"
            if resultCarrier && !boxedGenericArgument { return "Ljava/lang/Object;" }
            if binaryName == "kotlin/Array" {
                guard let arg = t.args.first else { throw JVMFrontendError(message: "JVM Array requires its element type.") }
                switch arg {
                case let .invariant(id), let .out(id):
                    return "[" + (try signatureType(id, boxed: true, sourceType: sourceArgument(0),
                                                    sourceFile: sourceFile, suppressWildcards: suppress,
                                                    unsuppressWildcards: unsuppress))
                default: return "[Ljava/lang/Object;"
                }
            }
            let erased = try type(id)
            if erased.referenceName?.hasPrefix("[") == true { return erased.descriptor }
            let variances = sema.types.nominalTypeParameterVariances(for: t.classSymbol)
            func argument(_ id: TypeID, source: TypeRefID?) throws -> String {
                if binaryName == "kotlin/coroutines/Continuation", case .unit = sema.types.kind(of: id) { return "Lkotlin/Unit;" }
                return try signatureType(id, boxed: true, parameterPosition: parameterPosition || unsuppress,
                                         boxedGenericArgument: true, sourceType: source, sourceFile: sourceFile, suppressWildcards: suppress,
                                         unsuppressWildcards: unsuppress)
            }
            func arguments(_ values: [TypeArg], variances: [TypeVariance], useSource: Bool = false) throws -> String {
                try values.enumerated().map { i, arg -> String in
                    let source = useSource ? sourceArgument(i) : nil
                    var argumentSuppresses = suppress
                    var argumentUnsuppresses = unsuppress
                    var argumentForcesWildcard = false
                    var annotatedSource = source
                    while let ref = annotatedSource, case let .annotated(base, annotations) = ast.arena.typeRef(ref) {
                        if let value = wildcardSuppression(annotations, in: sourceFile) {
                            argumentSuppresses = value
                            argumentUnsuppresses = !value
                        }
                        if let value = wildcardForcing(annotations, in: sourceFile) { argumentForcesWildcard = value }
                        annotatedSource = base
                    }
                    let varianceCode = variances.indices.contains(i)
                        ? (variances[i] == .out ? 2 : (variances[i] == .in ? 1 : 0)) : 0
                    func prefix(_ kind: Int, argumentType: TypeID? = nil) -> String {
                        LeanSignatureVariancePlanner.authoritativePrefix(
                            kind: kind, declVariance: varianceCode,
                            parameterPosition: parameterPosition || argumentUnsuppresses,
                            suppressed: argumentSuppresses,
                            argumentFinal: argumentType.map(argumentIsDefinitelyFinal) ?? false,
                            forcedWildcard: argumentForcesWildcard
                        )
                    }
                    switch arg {
                    case let .invariant(t): return prefix(0, argumentType: t) + (try argument(t, source: source))
                    case let .in(t): return prefix(1, argumentType: t) + (try argument(t, source: source))
                    case let .out(t): return prefix(2, argumentType: t) + (try argument(t, source: source))
                    case .star: return prefix(3)
                    }
                }.joined()
            }
            let args = try arguments(t.args, variances: variances, useSource: true)
            if !t.enclosingTypeArgs.isEmpty,
               erased.referenceName == binaryName,
               sema.symbols.symbol(t.classSymbol)?.flags.contains(.innerClass) == true
            {
                var owners: [SymbolID] = []
                var nextOwner = sema.symbols.parentSymbol(for: t.classSymbol)
                while let owner = nextOwner, let symbol = sema.symbols.symbol(owner) {
                    owners.append(owner)
                    guard symbol.flags.contains(.innerClass) else { break }
                    nextOwner = sema.symbols.parentSymbol(for: owner)
                }
                owners.reverse()
                let expectedCount = owners.reduce(0) { $0 + sema.types.nominalTypeParameterSymbols(for: $1).count }
                if expectedCount == t.enclosingTypeArgs.count, let first = owners.first {
                    var currentName = try className(first)
                    var result = "L" + currentName
                    var offset = 0
                    var validChain = true
                    for (index, owner) in owners.enumerated() {
                        if index > 0 {
                            let name = try className(owner)
                            guard name.hasPrefix(currentName + "$") else { validChain = false; break }
                            result += "." + String(name.dropFirst(currentName.count + 1))
                            currentName = name
                        }
                        let count = sema.types.nominalTypeParameterSymbols(for: owner).count
                        let ownerArgs = Array(t.enclosingTypeArgs[offset ..< offset + count])
                        let rendered = try arguments(ownerArgs, variances: sema.types.nominalTypeParameterVariances(for: owner))
                        if !rendered.isEmpty { result += "<" + rendered + ">" }
                        offset += count
                    }
                    if validChain, offset == expectedCount, binaryName.hasPrefix(currentName + "$") {
                        result += "." + String(binaryName.dropFirst(currentName.count + 1))
                        if !args.isEmpty { result += "<" + args + ">" }
                        return result + ";"
                    }
                }
            }
            let signatureOwner = resultCarrier ? binaryName : erased.referenceName!
            return "L" + signatureOwner + (args.isEmpty ? "" : "<" + args + ">") + ";"
        default:
            let t = try type(id)
            if (boxed || parameterPosition) && t == .unit { return "Lkotlin/Unit;" }
            return (boxed ? t.boxedCarrier : t).descriptor
        }
    }
    private func wildcardAnnotationValue(
        _ simpleName: String, annotations: [AnnotationNode], in file: ASTFile?
    ) -> Bool? {
        guard let file else { return nil }
        let expected = ["kotlin", "jvm", simpleName].map(context.interner.intern)
        for annotation in annotations {
            guard let symbol = resolveAnnotationSymbol(
                named: annotation.name, in: file, symbols: sema.symbols, interner: context.interner,
                types: sema.types, allowGlobalShortNameFallback: false
            ), sema.symbols.symbol(symbol)?.fqName == expected else { continue }
            let argument = annotation.arguments.first?.split(separator: "=").last?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return argument != "false"
        }
        return nil
    }

    private func wildcardSuppression(_ annotations: [AnnotationNode], in file: ASTFile?) -> Bool? {
        wildcardAnnotationValue("JvmSuppressWildcards", annotations: annotations, in: file)
    }

    private func wildcardForcing(_ annotations: [AnnotationNode], in file: ASTFile?) -> Bool? {
        wildcardAnnotationValue("JvmWildcard", annotations: annotations, in: file)
    }

    /// Kotlin/JVM uses argument finality when deciding whether an implicit
    /// covariant wildcard can name a subtype. Enum types are the exception:
    /// even simple enums are not final for this rule because enum entries can
    /// refine the enum type.
    private func argumentIsDefinitelyFinal(_ type: TypeID) -> Bool {
        switch sema.types.kind(of: type) {
        case .primitive(_, _), .stringStruct(_), .unit, .nullableUnit, .nothing(_):
            return true
        case let .classType(classType):
            guard let symbol = sema.symbols.symbol(classType.classSymbol) else { return false }
            switch symbol.kind {
            case .interface, .enumClass, .annotationClass:
                return false
            default:
                return !symbol.flags.contains(.openType)
                    && !symbol.flags.contains(.abstractType)
                    && !symbol.flags.contains(.sealedType)
            }
        default:
            return false
        }
    }

    private func declarationWildcardSuppression(for symbol: SymbolID) -> Bool? {
        var current: SymbolID? = symbol
        var visited: Set<SymbolID> = []
        while let id = current, visited.insert(id).inserted {
            if let record = sema.symbols.annotations(for: id).first(where: {
                $0.annotationFQName == "kotlin.jvm.JvmSuppressWildcards" && $0.useSiteTarget == nil
            }) {
                let argument = record.arguments.first?.split(separator: "=").last?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return argument != "false"
            }
            current = sema.symbols.parentSymbol(for: id)
        }
        return nil
    }

    func typeParameters(_ symbols: [SymbolID], declarations: [TypeParamDecl]) throws -> [JVMTypeParameter] {
        try typeParameters(symbols, declarations: declarations, sourceFile: nil)
    }

    private func typeParameters(
        _ symbols: [SymbolID], declarations: [TypeParamDecl], sourceFile: ASTFile?
    ) throws -> [JVMTypeParameter] {
        guard symbols.count == declarations.count else {
            throw JVMFrontendError(message: "Mismatched JVM type parameter declarations.")
        }
        return try zip(symbols, declarations).map { symbol, decl in
            let name = context.interner.resolve(decl.name)
            guard JVMPortableIdentifier.accepts(name) else { throw JVMFrontendError(message: "JVM type parameter needs an ASCII name.") }
            let bounds = sema.symbols.typeParameterUpperBounds(for: symbol)
            let boundSignatures = try bounds.enumerated().map { index, bound in
                let source = decl.upperBounds.count == bounds.count ? decl.upperBounds[index] : nil
                return try signatureType(bound, boxed: true, sourceType: source, sourceFile: sourceFile)
            }
            let firstBoundIsInterface = bounds.first.map { id in
                if case let .classType(type) = sema.types.kind(of: id) {
                    return sema.symbols.symbol(type.classSymbol)?.kind == .interface
                }
                return false
            } ?? false
            let signature = name
                + (firstBoundIsInterface ? "::" : ":")
                + (boundSignatures.first ?? "Ljava/lang/Object;")
                + boundSignatures.dropFirst().map { ":" + $0 }.joined()
            let parameterAnnotations = try annotations(for: symbol, target: nil).filter {
                !$0.descriptor.hasPrefix("Lkotlin/internal/")
            }
            return JVMTypeParameter(
                id: Int(symbol.rawValue),
                name: name,
                variance: decl.variance == .out ? 1 : (decl.variance == .in ? 0 : 2),
                bounds: try bounds.map(kotlinType),
                signature: signature,
                annotations: parameterAnnotations,
                isReified: decl.isReified
            )
        }
    }
    func describe(
        _ function: JVMFunction,
        signature: FunctionSignature,
        parameters: [TypeParamDecl],
        sourceDeclaration explicitSourceDeclaration: (SymbolID, FunDecl)? = nil
    ) throws -> JVMFunction {
        var f = function
        if f.reference.name.contains("$unsigned$") { f.sourceName = String(f.reference.name.components(separatedBy: "$unsigned$")[0]) }
        f.kotlinParameters = try signature.parameterTypes.map(kotlinType)
        let sourceDeclaration: (key: SymbolID, value: FunDecl)? = explicitSourceDeclaration.map { (key: $0.0, value: $0.1) } ?? sourceDeclarations.first {
            if let ref = references[$0.key] { return ref.name == function.reference.name && ref.owner == function.owner && ref.descriptor == function.reference.descriptor }
            if let method = methods[$0.key] { return method.name == function.reference.name && method.owner == function.owner && method.descriptor == function.reference.descriptor }
            return false
        }
        let declaration = sourceDeclaration?.value
        if let symbol = sourceDeclaration?.key {
            if let effect = sema.symbols.contractConditionEffect(for: symbol), effect.returnsValue == nil,
               signature.parameterTypes.indices.contains(effect.conditionParameterIndex),
               signature.parameterTypes[effect.conditionParameterIndex] == sema.types.booleanType {
                f.normalReturnConditionParameter = effect.conditionParameterIndex
            } else if let effect = sema.symbols.contractNonNullEffect(for: symbol), effect.appliesOnAnyReturn,
                      let index = signature.valueParameterSymbols.firstIndex(of: effect.parameterSymbol),
                      signature.parameterTypes.indices.contains(index), signature.parameterTypes[index] == sema.types.booleanType {
                f.normalReturnConditionParameter = index
            }
        }
        if let declaration {
            let sourceName = context.interner.resolve(declaration.name)
            f.sourceName = sourceName
            if declaration.receiverType != nil {
                f.javaParameters.append(JVMMethodParameter("$this$" + sourceName))
            }
            f.javaParameters += declaration.valueParams.map { JVMMethodParameter(context.interner.resolve($0.name)) }
            f.parameterVarargTypes = try declaration.valueParams.enumerated().map { i, p in p.isVararg ? try kotlinType(signature.parameterTypes[i]) : nil }
            for (i, p) in declaration.valueParams.enumerated() where p.isVararg {
                let element = try varargComponentType(signature.parameterTypes[i])
                if element.referenceName == nil, let primitive = JVMClasspathIndex.primitiveArrays.first(where: { $0.value == element }) {
                    f.kotlinParameters[i] = .named("kotlin/" + primitive.key, [], nullable: false)
                } else { f.kotlinParameters[i] = .named("kotlin/Array", [JVMKotlinTypeArgument(type: f.parameterVarargTypes[i]!, variance: 1)], nullable: false) }
            }
        }
        f.kotlinResult = try kotlinType(signature.returnType)
        if !f.isConstructor && f.reference.parameters.count == signature.parameterTypes.count + 1 { f.kotlinReceiver = try signature.receiverType.map(kotlinType) }
        let sourceFile = declaration.flatMap { ast.file(for: $0.range.start.file) }
        f.typeParameters = try typeParameters(
            Array(signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount)),
            declarations: parameters, sourceFile: sourceFile
        )
        let declarationSuppression = sourceDeclaration.flatMap { declarationWildcardSuppression(for: $0.key) }
        let parameterSignatures = try signature.parameterTypes.enumerated().map { index, type in
            let source = declaration?.valueParams[index].type
            var composableCarrier: JVMValueType?
            if let symbol = sourceDeclaration?.key, jvmComposableFunctions.contains(symbol),
               signature.valueParameterSymbols.indices.contains(index),
               sema.composableFunctionParameters.contains(signature.valueParameterSymbols[index]) {
                guard let declaration, declaration.receiverType == nil,
                      signature.receiverType == nil, signature.contextParameterTypes.isEmpty,
                      signature.typeParameterSymbols.isEmpty,
                      !declaration.isSuspend, !declaration.isInline, !declaration.isTailrec,
                      !declaration.valueParams.contains(where: { $0.isVararg || $0.hasDefaultValue }),
                      let plan = composeCallbackCarrier(type),
                      f.reference.parameters.count == signature.parameterTypes.count + JVMCompose.suffix.count,
                      f.reference.parameters[index] == plan.carrier,
                      Array(f.reference.parameters.dropFirst(signature.parameterTypes.count)) == JVMCompose.suffix,
                      case let .function(values, result, receiver, nullable, suspend, context, _) = f.kotlinParameters[index]
                else { throw JVMFrontendError(message: "Unsupported JVM @Composable parameter signature.") }
                composableCarrier = plan.carrier
                // The Kotlin metadata retains the logical callback shape; the
                // hidden composer arguments exist only in its JVM carrier.
                f.kotlinParameters[index] = .function(values, result, receiver: receiver,
                    nullable: nullable, isSuspend: suspend, context: context, isComposable: true)
            }
            return try signatureType(
                type, parameterPosition: true, sourceType: source, sourceFile: sourceFile,
                suppressWildcards: declarationSuppression == true,
                unsuppressWildcards: declarationSuppression == false,
                composableCallbackCarrier: composableCarrier
            )
        }
        let receiverSignature = try f.kotlinReceiver == nil ? "" : signatureType(
            signature.receiverType!, parameterPosition: true, sourceType: declaration?.receiverType,
            sourceFile: sourceFile, suppressWildcards: declarationSuppression == true,
            unsuppressWildcards: declarationSuppression == false
        )
        let returnSignature = try f.isConstructor ? "V" : signatureType(
            signature.returnType, sourceType: declaration?.returnType, sourceFile: sourceFile,
            suppressWildcards: declarationSuppression == true,
            unsuppressWildcards: declarationSuppression == false
        )
        let typeParameters = f.typeParameters.isEmpty ? "" : "<" + f.typeParameters.map(\.signature).joined() + ">"
        f.genericSignature = typeParameters + "(" + receiverSignature + parameterSignatures.joined() + ")" + returnSignature
        if let symbol = sourceDeclaration?.key, jvmComposableFunctions.contains(symbol),
           let closing = f.genericSignature?.lastIndex(of: ")") {
            let hiddenParameters = f.reference.parameters.dropFirst(signature.parameterTypes.count)
            f.genericSignature?.insert(contentsOf: hiddenParameters.map(\.descriptor).joined(), at: closing)
        }
        if let declaration, declaration.valueParams.contains(where: \.isVararg) {
            let varargSignatures = zip(declaration.valueParams, parameterSignatures).map { parameter, signature in
                (parameter.isVararg ? "[" : "") + signature
            }
            f.genericSignature = typeParameters + "(" + receiverSignature + varargSignatures.joined() + ")" + returnSignature
            let hasTerminalVararg = declaration.valueParams.last?.isVararg == true
                && f.reference.parameters.last?.descriptor.hasPrefix("[") == true
            if hasTerminalVararg {
                f.access = (f.access ?? 9) | 0x80
            }
        }
        return f
    }
}
