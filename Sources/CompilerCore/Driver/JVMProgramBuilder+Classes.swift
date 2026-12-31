import Foundation

final class JVMClassPlan {
    let symbol: SymbolID
    let name: String
    let declaration: ClassDecl?
    let interface: InterfaceDecl?
    var object: ObjectDecl?
    var companionOwner: SymbolID?
    var enumParent: SymbolID?
    var enumEntry: EnumEntryDecl?
    var outer: SymbolID?
    var isAnonymous = false
    var isLocalNominal = false
    var foreignAnnotation: JVMClassInfo?
    var captures: [JVMAnonymousCapture] = []
    var escapesInline = false
    var isFacade = false
    var delegateFields: [(SymbolID, ExprID, JVMField)] = []
    var propertyTokens: [SymbolID: JVMField] = [:]
    var delegatedMethods: [(SymbolID, JVMForeignMethod, JVMForeignMethod, JVMField)] = []
    var delegatedProperties: [(JVMProperty, JVMProperty, JVMField)] = []
    var anonymousSuper: JVMForeignMethod?
    var isJvmRecord = false
    var enclosingMethod: JVMEnclosingMethod?
    var isInner: Bool { declaration?.isInner == true }
    var isObject: Bool { object != nil && !isAnonymous }
    var isEnum: Bool { declaration?.modifiers.contains(.enumModifier) == true && enumParent == nil }
    var superclass = "java/lang/Object"
    var interfaces: [String] = []
    var properties: [(DeclID, PropertyDecl, JVMProperty)] = []
    var methods: [(FunDecl, JVMForeignMethod)] = []
    var methodSymbols: [String: SymbolID] = [:]
    var constructors: [(SymbolID, ConstructorDecl, Bool)] = []
    var isAnnotation: Bool { declaration?.modifiers.contains(.annotationClass) == true || foreignAnnotation != nil }
    let isValue: Bool
    var isInterface: Bool { interface != nil || isAnnotation }
    var modifiers: Modifiers { declaration?.modifiers ?? interface!.modifiers }
    init(
        symbol: SymbolID,
        name: String,
        declaration: ClassDecl? = nil,
        interface: InterfaceDecl? = nil,
        isValue: Bool? = nil
    ) {
        self.symbol = symbol; self.name = name; self.declaration = declaration; self.interface = interface
        self.isValue = isValue ?? (declaration?.modifiers.contains(.value) == true)
    }
}

extension JVMProgramBuilder {
    private func isKotlinNumberSubclass(_ symbol: SymbolID) -> Bool {
        var pending = [symbol]
        var visited = Set<SymbolID>()
        while let current = pending.popLast() {
            guard visited.insert(current).inserted,
                  let declaration = sema.symbols.symbol(current) else { continue }
            if declaration.fqName == KnownCompilerNames(interner: context.interner).kotlinNumberFQName {
                return true
            }
            pending.append(contentsOf: sema.symbols.directSupertypes(for: current))
        }
        return false
    }

    func className(_ symbol: SymbolID) throws -> String {
        guard let declaration = sema.symbols.symbol(symbol) else { throw JVMFrontendError(message: "Missing JVM class symbol.") }
        return JVMClasspathIndex.binaryName(declaration.id, sema: sema, ctx: context)
    }
    func access(_ modifiers: Modifiers, final: Bool = false) -> UInt16 {
        let visibility: UInt16 = modifiers.contains(.private) ? 2 : (modifiers.contains(.protected) ? 4 : 1)
        return visibility | (final ? 16 : 0)
    }
    func memberFinal(_ modifiers: Modifiers) -> Bool {
        !modifiers.contains(.abstract) && (modifiers.contains(.final) || modifiers.intersection([.open, .override]).isEmpty)
    }
    func functionReference(_ function: FunDecl, symbol: SymbolID, member: Bool, allowComposable: Bool = false) throws -> JVMFunctionReference {
        let allowed: Modifiers = member ? [.actual, .public, .private, .internal, .protected, .open, .final, .abstract, .override, .inline, .tailrec, .suspend, .operator, .infix] : [.actual, .public, .private, .internal, .inline, .tailrec, .suspend, .operator, .infix]
        guard function.modifiers.subtracting(allowed).isEmpty,
              let signature = sema.symbols.functionSignature(for: symbol) else { throw JVMFrontendError(message: "Unsupported JVM M5 function declaration.", range: function.range) }
        guard function.contextReceivers.count == signature.contextParameterTypes.count,
              function.contextReceivers.allSatisfy({ $0.isContextParameter && $0.name != nil }) else {
            throw JVMFrontendError(message: "JVM functions require named context parameters.", range: function.range)
        }
        let interfaceMember = sema.symbols.parentSymbol(for: symbol).flatMap { sema.symbols.symbol($0)?.kind } == .interface
        if function.isTailrec && member && (!memberFinal(function.modifiers) || interfaceMember && !function.modifiers.contains(.private)) {
            throw JVMFrontendError(message: "tailrec is prohibited on open JVM members.", range: function.range)
        }
        if function.isInline { inlineDeclarations[symbol] = function }
        sourceParameters[symbol] = function.valueParams
        sourceDeclarations[symbol] = function
        let name = context.interner.resolve(function.name)
        guard Self.isUnqualifiedJvmMethodName(name) else { throw JVMFrontendError(message: "Unsupported JVM function name.", range: function.range) }
        try validateSignature(signature, instance: member, extensionReceiver: function.receiverType != nil)
        if function.receiverType != nil { extensionSymbols.insert(symbol) }
        var parameters = try (
            (function.receiverType == nil ? [] : [signature.receiverType].compactMap { $0 })
                + signature.contextParameterTypes
                + signature.parameterTypes
        ).map(parameterType)
        let valueParameterOffset = (function.receiverType == nil ? 0 : 1) + signature.contextParameterTypes.count
        for (i, parameter) in function.valueParams.enumerated() where parameter.isVararg {
            let component = try varargComponentType(signature.parameterTypes[i])
            parameters[i + valueParameterOffset] = .reference("[" + component.descriptor, nullable: false)
        }
        let mappedResult = try functionReturnType(signature.returnType)
        let result = nominalRangeResultType(for: symbol, mapped: mappedResult) ?? mappedResult
        let unsigned = parameters.contains { $0.unsignedName != nil }
        if sema.composableFunctions.contains(symbol) {
            guard context.jvmImports?.hasComposeRuntime == true else {
                throw JVMFrontendError(message: "JVM @Composable requires a compatible AndroidX Compose Runtime on the classpath.", range: function.range)
            }
            guard allowComposable, function.receiverType == nil, !function.isSuspend, !function.isInline, !function.isTailrec,
                  parameters.count <= 10, !unsigned,
                  !function.valueParams.contains(where: \.isVararg),
                  (
                    !signature.valueParameterSymbols.contains(where: sema.composableFunctionParameters.contains)
                    || (
                        !member && function.contextReceivers.isEmpty && signature.contextParameterTypes.isEmpty &&
                        signature.receiverType == nil && signature.typeParameterSymbols.isEmpty &&
                        !function.valueParams.contains(where: \.hasDefaultValue) &&
                        signature.valueParameterSymbols.enumerated().allSatisfy { index, symbol in
                            guard sema.composableFunctionParameters.contains(symbol) else { return true }
                            guard signature.parameterTypes.indices.contains(index),
                                  case let .functionType(callback) = sema.types.kind(of: signature.parameterTypes[index]),
                                  callback.params.isEmpty, callback.receiver == nil,
                                  callback.nullability == .nonNull, !callback.isSuspend,
                                  callback.contextReceivers.isEmpty,
                                  case .unit = sema.types.kind(of: callback.returnType) else { return false }
                            return composeCallbackCarrier(signature.parameterTypes[index]) != nil
                        }
                    )
                  )
            else {
                throw JVMFrontendError(message: "JVM @Composable supports ordinary top-level functions with at most ten parameters and without vararg parameters.", range: function.range)
            }
            for (index, parameter) in signature.valueParameterSymbols.enumerated()
                where sema.composableFunctionParameters.contains(parameter) {
                guard valueParameterOffset == 0,
                      let plan = composeCallbackCarrier(signature.parameterTypes[index])
                else { throw JVMFrontendError(message: "Unsupported JVM @Composable parameter.", range: function.range) }
                parameters[index] = plan.carrier
                functionArities.insert(plan.arity)
            }
            parameters += JVMCompose.suffix
            if function.valueParams.contains(where: \.hasDefaultValue) { parameters.append(.int) }
            jvmComposableFunctions.insert(symbol)
        }
        var internalName = unsigned ? name + "$unsigned$" + JVMNameHash.suffix(parameters.map { ($0.unsignedName ?? "_") + ($0.isNullable ? "?" : "") }.joined()) : name
        if let annotation = sema.symbols.annotations(for: symbol).first(where: {
            $0.annotationFQName == KnownCompilerAnnotation.jvmName.qualifiedName && $0.useSiteTarget != "file"
        }), let raw = annotation.arguments.first {
            let literal = raw.components(separatedBy: "=").last!.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = ("[" + literal + "]").data(using: .utf8), let names = try? JSONSerialization.jsonObject(with: data) as? [String], let explicit = names.first, (JVMPortableIdentifier.accepts(explicit) || context.options.stdlibOnly && JVMPortableIdentifier.accepts(explicit.replacingOccurrences(of: "-", with: "_"))) else { throw JVMFrontendError(message: "Invalid JVM method name.") }
            internalName += "$jvmName$" + explicit
        }
        return JVMFunctionReference(name: internalName, parameters: parameters, result: result, isSuspend: function.isSuspend)
    }
    func functionReturnType(_ id: TypeID) throws -> JVMValueType {
        let actual = specialized(id)
        if case .nothing(.nullable) = sema.types.kind(of: actual) {
            return .reference("java/lang/Void", nullable: true)
        }
        return try type(actual)
    }
    func validateSignature(_ signature: FunctionSignature, instance: Bool, extensionReceiver: Bool = false) throws {
        let parameterTypes = (extensionReceiver ? [signature.receiverType].compactMap { $0 } : [])
            + signature.contextParameterTypes
            + signature.parameterTypes
        let parameters = try parameterTypes.map(parameterType)
        guard !parameters.contains(.unit), parameters.reduce(instance ? 1 : 0, { $0 + $1.width }) <= 255,
              !parameterTypes.contains(where: { if case .nothing = sema.types.kind(of: $0) { return true }; return false }) else {
            throw JVMFrontendError(message: "Unsupported JVM signature or method parameter slot limit exceeded.")
        }
    }
    /// Only source declarations emitted by this compilation, and catalog inline
    /// bodies selected from them, can introduce local or anonymous JVM classes.
    /// Residual declarations exist for resolution even when no emitted code
    /// references them; eagerly preparing their objects would require arbitrary
    /// unrelated stdlib supertypes in every consumer classpath.
    func nominalPreparationExpressionIDs() -> [ExprID] {
        let arena = ast.arena
        let bindings = sema.bindings
        var pending = arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            let origin = arena.exprRange(id).flatMap { context.sourceManager.origin(of: $0.start.file) }
            // Keep user expressions, including producer sources and synthetic
            // expressions whose origin is unknown. Exclude only known stdlib
            // declarations until an actual inline binding makes them relevant.
            return origin?.isBundledStdlib == true ? nil : id
        }
        var visitedExpressions: Set<ExprID> = []
        var visitedInlineDeclarations: Set<SymbolID> = []
        func includeInlineBody(_ symbol: SymbolID?) {
            guard let symbol, let declaration = inlineDeclarations[symbol],
                  visitedInlineDeclarations.insert(symbol).inserted else { return }
            pending.append(contentsOf: exprIDs(in: declaration.range))
            // Default expressions and their nested declarations are also
            // emitted when an inlined call omits an argument.
            for parameter in declaration.valueParams {
                guard let expression = parameter.defaultValue else { continue }
                pending.append(expression)
                if let range = arena.exprRange(expression) {
                    pending.append(contentsOf: exprIDs(in: range))
                }
            }
        }
        func includePropertyGetter(_ property: SymbolID?) {
            guard let property else { return }
            includeInlineBody(sema.symbols.extensionPropertyGetterAccessor(for: property))
        }
        while let id = pending.popLast() {
            guard visitedExpressions.insert(id).inserted else { continue }
            includeInlineBody(bindings.extensionPropertyGetterCalls[id]?.chosenCallee)
            if case .callableRef = arena.expr(id) {
                let target = bindings.callableReferenceBinding(for: id)?.chosenCallee
                    ?? bindings.identifierSymbol(for: id)
                // Match reflectionReference's source-expansion gate. Ordinary
                // public inline callable references invoke their facade;
                // InlineOnly/reified references instead emit the source body.
                if let target {
                    let inlineOnly = inlineDeclarations[target]?.annotations.contains {
                        KnownCompilerAnnotation.inlineOnly.matches($0.name)
                    } == true
                    if inlineOnly || sema.symbols.functionSignature(for: target)?.reifiedTypeParameterIndices.isEmpty == false {
                        includeInlineBody(target)
                    }
                }
                includePropertyGetter(target)
            } else {
                includeInlineBody(bindings.callBinding(for: id)?.chosenCallee)
            }
            includePropertyGetter(bindings.identifierSymbol(for: id))
            if let components = bindings.destructuringComponentCallees[id] {
                for symbol in components.values { includeInlineBody(symbol) }
            }
        }
        // Preserve the old arena discovery order for deterministic nominal
        // planning, even though the reachability worklist is unordered.
        return visitedExpressions.sorted { $0.rawValue < $1.rawValue }
    }

    func prepareClasses(_ declarations: [DeclID]) throws {
        try collectNominals(declarations)
        for expression in nominalPreparationExpressionIDs() {
            guard let expr = ast.arena.expr(expression) else { continue }
            if case let .objectLiteral(_, id?, _) = expr, let symbol = sema.bindings.declSymbol(for: id), classes[symbol] == nil {
                try collectNominals([id], anonymous: true)
            } else if case let .localNominalDecl(id, _) = expr,
                      let symbol = sema.bindings.declSymbol(for: id), classes[symbol] == nil,
                      case .classDecl = ast.arena.decl(id) {
                try collectNominals([id])
                classes[symbol]?.isLocalNominal = true
            }
        }
        try prepareLocalNominalCaptures()
        try generatedDeclarations.prepare()
        for plan in classes.values.sorted(by: { $0.name < $1.name }) {
            let numberSubclass = isKotlinNumberSubclass(plan.symbol)
            guard plan.name.split(whereSeparator: { $0 == "/" || $0 == "$" }).allSatisfy({ component in
                Self.isJvmClassIdentifier(String(component))
                    || plan.isAnonymous && !component.isEmpty && component.utf8.allSatisfy { (48...57).contains($0) }
            }) else { throw JVMFrontendError(message: "JVM classes require valid identifier names.") }
            if plan.isJvmRecord { plan.superclass = "java/lang/Record" }
            if let parent = plan.enumParent { plan.superclass = classes[parent]!.name }
            for parent in plan.enumParent == nil ? sema.symbols.directSupertypes(for: plan.symbol) : [] {
                let sourceName = try className(parent)
                // A source declaration takes precedence over a JVM alias with
                // the same name; generated subclasses must implement the
                // emitted source type rather than its platform replacement.
                let name = classes[parent] == nil
                    ? JVMClasspathIndex.builtinName(sourceName) ?? sourceName
                    : sourceName
                if name == "kotlin/Any" { continue }
                if plan.isEnum && sourceName == "kotlin/Enum" { plan.superclass = "java/lang/Enum"; continue }
                if !context.options.stdlibOnly && ["kotlin/reflect/KProperty", "kotlin/reflect/KMutableProperty"].contains(sourceName) { throw JVMFrontendError(message: "JVM does not support source implementations of reflection interfaces.") }
                if !context.options.stdlibOnly && sourceName == "kotlin/Result" { throw JVMFrontendError(message: "JVM M7 does not support source implementations of Result.") }
                guard classes[parent] != nil || context.jvmImports?.classes[name] != nil || JVMClasspathIndex.builtinName(sourceName) != nil else { throw JVMFrontendError(message: "Unsupported JVM supertype: \(name)") }
                if sema.symbols.symbol(parent)?.kind == .interface { plan.interfaces.append(name) }
                else {
                    guard !plan.isInterface, plan.superclass == "java/lang/Object", context.jvmImports?.classes[name].map({ $0.flags & 16 == 0 }) ?? true else { throw JVMFrontendError(message: "Invalid JVM superclass.") }
                    plan.superclass = name
                }
            }
            let functionIDs = plan.declaration?.memberFunctions ?? plan.interface!.memberFunctions
            for id in functionIDs {
                guard case let .funDecl(f) = ast.arena.decl(id), let symbol = sema.bindings.declSymbol(for: id) else { throw JVMFrontendError(message: "Missing JVM member function.") }
                let ref = try functionReference(f, symbol: symbol, member: true)
                let sourceName = context.interner.resolve(f.name)
                let numberMethodNames = [
                    "toByte": "byteValue",
                    "toShort": "shortValue",
                    "toInt": "intValue",
                    "toLong": "longValue",
                    "toFloat": "floatValue",
                    "toDouble": "doubleValue",
                ]
                let methodName = numberSubclass && ref.parameters.isEmpty
                    ? numberMethodNames[sourceName] ?? ref.name
                    : ref.name
                let staticMethod = plan.isObject && plan.companionOwner == nil && isJvmStatic(symbol)
                var method = JVMForeignMethod(owner: plan.name, name: methodName, descriptor: ref.descriptor, parameters: ref.parameters, result: ref.result, isStatic: staticMethod, isInterface: plan.isInterface, isAbstract: f.modifiers.contains(.abstract) || (plan.isInterface && f.body == .unit))
                method.isSpecial = !method.isStatic && f.modifiers.contains(.private)
                method.isSuspend = f.isSuspend
                methods[symbol] = method; plan.methods.append((f, method))
                plan.methodSymbols[method.name + method.descriptor] = symbol
            }
            try prepareProperties(plan, ids: plan.declaration?.memberProperties ?? plan.interface!.memberProperties)
            try prepareNominalMembers(plan)
            if let c = plan.declaration, !plan.isAnnotation, !plan.isObject, !plan.isAnonymous, plan.enumParent == nil {
                let owner = sema.symbols.symbol(plan.symbol)!
                for symbol in sema.symbols.lookupAll(fqName: owner.fqName + [context.interner.intern("<init>")]) {
                    if let entry = sema.symbols.symbol(symbol), entry.declSite == nil, entry.flags.contains(.synthetic) { continue }
                    if sema.symbols.symbol(symbol)?.flags.contains(.expectDeclaration) == true
                        || sema.symbols.parentSymbol(for: symbol).flatMap({ sema.symbols.symbol($0) })?.flags.contains(.expectDeclaration) == true { continue }
                    guard let signature = sema.symbols.functionSignature(for: symbol), let site = sema.symbols.symbol(symbol)?.declSite else { throw JVMFrontendError(message: "Missing JVM constructor signature.") }
                    let primary = site == c.range
                    let declaration: ConstructorDecl
                    if primary { declaration = ConstructorDecl(range: c.range, modifiers: c.primaryConstructorModifiers, annotations: c.primaryConstructorAnnotations, valueParams: c.primaryConstructorParams) }
                    else if let secondary = c.secondaryConstructors.first(where: { $0.range == site }) { declaration = secondary }
                    else { throw JVMFrontendError(message: "Missing JVM secondary constructor.") }
                    sourceParameters[symbol] = declaration.valueParams
                    guard declaration.modifiers.subtracting([.actual, .public, .protected, .internal, .private]).isEmpty else { throw JVMFrontendError(message: "Unsupported JVM constructor modifiers.") }
                    try validateSignature(signature, instance: true)
                    let valueParameters = try signature.parameterTypes.enumerated().map { index, parameter -> JVMValueType in
                        guard declaration.valueParams.indices.contains(index), declaration.valueParams[index].isVararg else { return try parameterType(parameter) }
                        let component = try varargComponentType(parameter)
                        return .reference("[" + component.descriptor, nullable: false)
                    }
                    let parameters = try hiddenConstructorTypes(plan) + valueParameters
                    guard parameters.reduce(plan.isEnum ? 3 : 1, { $0 + $1.width }) <= 255 else { throw JVMFrontendError(message: "JVM constructor parameter slot limit exceeded.", range: declaration.range) }
                    methods[symbol] = JVMForeignMethod(owner: plan.name, name: "<init>", descriptor: "(" + parameters.map(\.descriptor).joined() + ")V", parameters: parameters, result: .reference(plan.name, nullable: false), isStatic: false, isInterface: false, isAbstract: false)
                    plan.constructors.append((symbol, declaration, primary))
                }
            }
        }
        try renameOwnerBackingFieldsForCompanionCollisions()
    }

    private func renamedField(_ field: JVMField, name: String) -> JVMField {
        var renamed = JVMField(owner: field.owner, name: name, type: field.type, access: field.access)
        renamed.annotations = field.annotations
        renamed.isDeprecated = field.isDeprecated
        renamed.constantValue = field.constantValue
        return renamed
    }

    private func ownerFieldCollision(owner: JVMClassPlan, companion: JVMClassPlan, name: String, type: JVMValueType) -> Bool {
        owner.properties.contains {
            $0.2.field?.name == name && $0.2.field?.type.descriptor == type.descriptor
        } || companion.properties.contains {
            $0.2.field?.name == name && $0.2.field?.type.descriptor == type.descriptor
        } || (owner.declaration?.enumEntries.contains {
            context.interner.resolve($0.name) == name && type.referenceName == owner.name
        } ?? false)
    }

    private func renameCompanionField(_ companion: JVMClassPlan, field: JVMField, name: String) throws {
        guard let index = companion.properties.firstIndex(where: {
            $0.2.field?.name == field.name && $0.2.field?.type.descriptor == field.type.descriptor
        }) else { throw JVMFrontendError(message: "Missing JVM companion backing field.") }
        let entry = companion.properties[index]
        var property = entry.2
        property.field = renamedField(field, name: name)
        companion.properties[index] = (entry.0, entry.1, property)
        if let symbol = sema.bindings.declSymbol(for: entry.0) { properties[symbol] = property }
    }

    private func renameOwnerBackingFieldsForCompanionCollisions() throws {
        for companion in classes.values where companion.companionOwner != nil {
            guard interfaceCompanionStorage(companion) == nil,
                  let ownerSymbol = companion.companionOwner,
                  let owner = classes[ownerSymbol]
            else { continue }
            let relocated = companion.properties.compactMap { $0.2.field }.filter { field in
                field.access & 8 != 0 && field.owner == owner.name
            }
            guard !relocated.isEmpty else { continue }
            for index in owner.properties.indices {
                let entry = owner.properties[index]
                var property = entry.2
                guard let field = property.field else { continue }
                let collisions = relocated.filter { $0.name == field.name }
                guard !collisions.isEmpty else { continue }
                if field.access & 2 != 0 {
                    let candidate = field.name + "$1"
                    guard !ownerFieldCollision(owner: owner, companion: companion, name: candidate, type: field.type) else {
                        throw JVMFrontendError(message: "JVM platform declaration clash on field '\(candidate)'.", range: entry.1.range)
                    }
                    property.field = renamedField(field, name: candidate)
                    owner.properties[index] = (entry.0, entry.1, property)
                    if let symbol = sema.bindings.declSymbol(for: entry.0) { properties[symbol] = property }
                } else if let privateCollision = collisions.first(where: { $0.access & 2 != 0 }) {
                    let candidate = privateCollision.name + "$1"
                    guard !ownerFieldCollision(owner: owner, companion: companion, name: candidate, type: privateCollision.type) else {
                        throw JVMFrontendError(message: "JVM platform declaration clash on field '\(candidate)'.", range: entry.1.range)
                    }
                    try renameCompanionField(companion, field: privateCollision, name: candidate)
                } else {
                    guard !collisions.contains(where: { $0.type.descriptor == field.type.descriptor }) else {
                        throw JVMFrontendError(message: "JVM platform declaration clash on field '\(field.name)'.", range: entry.1.range)
                    }
                }
            }
        }
    }

    func prepareProperties(_ plan: JVMClassPlan, ids propertyIDs: [DeclID]) throws {
        if plan.companionOwner.flatMap({ classes[$0]?.isInterface }) == true {
            let hasInterfaceCompanionJvmField = propertyIDs.contains { id in
                guard case .propertyDecl = ast.arena.decl(id),
                      let symbol = sema.bindings.declSymbol(for: id) else { return false }
                return sema.symbols.annotations(for: symbol).contains { $0.annotationFQName == KnownCompilerAnnotation.jvmField.qualifiedName }
            }
            if hasInterfaceCompanionJvmField {
                for id in propertyIDs {
                    guard case let .propertyDecl(p) = ast.arena.decl(id),
                          let symbol = sema.bindings.declSymbol(for: id) else { continue }
                    let exposedField = sema.symbols.annotations(for: symbol).contains { $0.annotationFQName == KnownCompilerAnnotation.jvmField.qualifiedName }
                    guard exposedField,
                          !p.isVar,
                          !p.modifiers.contains(.const),
                          p.getter == nil,
                          p.setter == nil,
                          p.modifiers.intersection([.private, .protected, .internal]).isEmpty else {
                        throw JVMFrontendError(message: "JVM @JvmField properties in interface companions must all be public final vals annotated with @JvmField.", range: p.range)
                    }
                }
            }
        }
        for id in propertyIDs {
            guard case let .propertyDecl(p) = ast.arena.decl(id), let symbol = sema.bindings.declSymbol(for: id), let propertyType = sema.symbols.propertyType(for: symbol),
                  (p.typeParams.isEmpty || plan.isFacade && p.receiverType != nil), p.contextReceivers.isEmpty,
                  p.modifiers.subtracting([.actual, .public, .private, .protected, .internal, .open, .final, .abstract, .override, .lateinit, .const, .inline]).isEmpty,
                  p.getter?.isInline != true, p.setter?.isInline != true else { throw JVMFrontendError(message: "Unsupported JVM property declaration.") }
            guard !sema.composableFunctions.contains(symbol) else {
                throw JVMFrontendError(message: "JVM @Composable property accessors are unsupported.", range: p.range)
            }
            guard !plan.isInterface || (!p.modifiers.contains(.private) && p.getter?.visibility != .private && p.setter?.visibility != .private) else { throw JVMFrontendError(message: "JVM M5 does not support private interface accessors.", range: p.range) }
            let name = context.interner.resolve(p.name)
            let mappedPropertyType = plan.isAnnotation ? try annotationElementType(self.type(propertyType)) : try self.type(propertyType)
            let type = nominalRangeResultType(for: symbol, mapped: mappedPropertyType) ?? mappedPropertyType
            let backingFieldSemanticType = p.explicitBackingField == nil ? propertyType : (sema.symbols.backingFieldSymbol(for: symbol)
                .flatMap { sema.symbols.propertyType(for: $0) } ?? propertyType)
            let mappedBackingFieldType = try self.type(backingFieldSemanticType)
            let backingFieldType = nominalRangeResultType(for: symbol, mapped: mappedBackingFieldType)
                ?? mappedBackingFieldType
            let extensionReceiverSemantic = sema.symbols.extensionPropertyReceiverType(for: symbol)
            let extensionReceiver = try extensionReceiverSemantic.map(self.type)
            let getterParameters = extensionReceiver.map { [$0] } ?? []
            let setterParameters = getterParameters + [type]
            guard JVMPortableIdentifier.accepts(name), type != .unit else { throw JVMFrontendError(message: "Unsupported JVM property name/type.") }
            let isAbstract = p.modifiers.contains(.abstract) || (plan.isInterface && (p.getter?.body ?? .unit) == .unit)
            let capital = String(name.prefix(1)).uppercased() + name.dropFirst()
            let booleanIs = name.hasPrefix("is") && name.count > 2 && name.dropFirst(2).first!.isUppercase
            let collectionGetter = collectionPropertyGetter(plan, name: name)
            let getterName = try explicitAccessorJvmName(for: symbol, target: "get") ?? (plan.isJvmRecord ? name : (collectionGetter ?? (plan.isAnnotation ? name : (booleanIs ? name : "get" + capital))))
            let setterName = try explicitAccessorJvmName(for: symbol, target: "set") ?? (booleanIs ? "set" + name.dropFirst(2) : "set" + capital)
            var getter = JVMForeignMethod(owner: plan.name, name: getterName, descriptor: "(" + getterParameters.map(\.descriptor).joined() + ")" + type.descriptor, parameters: getterParameters, result: type, isStatic: plan.isFacade, isInterface: plan.isInterface, isAbstract: isAbstract)
            getter.isSpecial = !plan.isFacade && (p.getter?.visibility == .private || p.modifiers.contains(.private))
            var setter: JVMForeignMethod?
            if p.isVar {
                setter = JVMForeignMethod(owner: plan.name, name: setterName, descriptor: "(" + setterParameters.map(\.descriptor).joined() + ")V", parameters: setterParameters, result: .unit, isStatic: plan.isFacade, isInterface: plan.isInterface, isAbstract: p.modifiers.contains(.abstract) || (plan.isInterface && (p.setter?.body ?? .unit) == .unit))
                setter?.isSpecial = !plan.isFacade && (p.setter?.visibility == .private || p.modifiers.contains(.private))
            }
            if case .nothing = sema.types.kind(of: propertyType) { throw JVMFrontendError(message: "JVM M5 does not expose Nothing properties; specify a supported type.", range: p.range) }
            let validator = DeclarationPositionValidator(astArena: ast.arena, interner: context.interner, diagnostics: nil)
            let backing = sema.symbols.backingFieldSymbol(for: symbol) ?? symbol
            let usesField: (ExprID) -> Bool = { self.sema.bindings.identifierSymbol(for: $0) == backing }
            let hasField = extensionReceiver == nil && !plan.isInterface && !p.modifiers.contains(.abstract) &&
                (p.explicitBackingField != nil || !validator.accessorHasBody(p.getter) || (p.isVar && !validator.accessorHasBody(p.setter)) ||
                 validator.accessorUsesBackingField(p.getter, isBackingFieldReference: usesField) ||
                 validator.accessorUsesBackingField(p.setter, isBackingFieldReference: usesField))
            var fieldModifiers = p.modifiers
            if p.modifiers.contains(.lateinit), let visibility = p.setter?.visibility {
                fieldModifiers.subtract([.public, .private, .protected, .internal])
                switch visibility {
                case .public: fieldModifiers.insert(.public)
                case .private: fieldModifiers.insert(.private)
                case .protected: fieldModifiers.insert(.protected)
                case .internal: fieldModifiers.insert(.internal)
                }
            }
            let exposedField = sema.symbols.annotations(for: symbol).contains { $0.annotationFQName == KnownCompilerAnnotation.jvmField.qualifiedName }
            guard !exposedField || (hasField && p.delegateExpression == nil) else {
                throw JVMFrontendError(message: "JVM @JvmField property must have a backing field.", range: p.range)
            }
            let usesPrivateBackingField = hasField && p.modifiers.contains(.private)
                && p.getter == nil && p.setter == nil && p.delegateExpression == nil
                && !p.modifiers.contains(.lateinit) && !exposedField
                && !sema.bindings.callableReferenceBindings.values.contains { reference in
                    reference.chosenCallee == symbol || sema.symbols.propertySymbol(forAccessor: reference.chosenCallee) == symbol
                }
            let staticObjectField = exposedField && plan.isObject
            let ownerInitializedCompanion = plan.companionOwner != nil && interfaceCompanionStorage(plan) == nil
            let interfaceCompanionFieldOwner = staticObjectField
                && plan.companionOwner.flatMap({ classes[$0]?.isInterface }) == true
                ? plan.companionOwner.flatMap { classes[$0]?.name }
                : nil
            let staticObjectFieldOwner = staticObjectField && (ownerInitializedCompanion || interfaceCompanionFieldOwner != nil) ? (plan.companionOwner.flatMap { classes[$0]?.name } ?? plan.name) : plan.name
            let immutableField = !p.isVar && (!plan.isObject || staticObjectField)
            let propertyAnnotationRecords = try annotationRecords(for: symbol)
            let fieldAnnotations = propertyAnnotationRecords.filter { $0.useSiteTarget == nil || $0.useSiteTarget == "field" }
            let hasVolatileField = fieldAnnotations.contains { $0.annotationFQName == "kotlin.jvm.Volatile" }
            if hasVolatileField && !p.isVar {
                throw JVMFrontendError(message: "'@Volatile' annotation cannot be used on immutable properties.", range: p.range)
            }
            let fieldFlagAccess: UInt16 = (hasVolatileField ? 0x40 : 0)
                | (fieldAnnotations.contains { $0.annotationFQName == "kotlin.jvm.Transient" } ? 0x80 : 0)
            let field = hasField && p.delegateExpression == nil ? JVMField(owner: staticObjectFieldOwner, name: name, type: backingFieldType, access: (p.modifiers.contains(.lateinit) || exposedField ? self.access(fieldModifiers) : 2) | (plan.isFacade || staticObjectField ? 8 : 0) | (immutableField ? 16 : 0) | fieldFlagAccess) : nil
            var property = JVMProperty(name: name, type: type, getter: getter, setter: setter, field: field, modifiers: p.modifiers)
            property.isDirectField = interfaceCompanionFieldOwner != nil
            // Authored @JvmField uses its physical field, but retain the existing
            // accessor ABI until property metadata can represent accessorless vars.
            // Do not bypass non-default accessors accepted by older source paths.
            property.usesAuthoredFieldAccess = exposedField && field?.type == type
                && p.getter == nil && p.setter == nil && p.explicitBackingField == nil
                && p.modifiers.intersection([.lateinit, .open, .override]).isEmpty
                && !propertyAnnotationRecords.contains { ["get", "set", "setparam"].contains($0.useSiteTarget ?? "") }
            property.isGetterInline = p.modifiers.contains(.inline) || p.getter?.isInline == true
            property.isSetterInline = p.modifiers.contains(.inline) || p.setter?.isInline == true
            property.usesPrivateBackingField = usesPrivateBackingField
            property.kotlinType = try kotlinType(propertyType)
            property.kotlinReceiver = try extensionReceiverSemantic.map(kotlinType)
            property.genericSignature = try signatureType(propertyType)
            property.fieldGenericSignature = try signatureType(backingFieldSemanticType)
            property.receiverGenericSignature = try extensionReceiverSemantic.map { try signatureType($0, parameterPosition: true) }
            property.customGetter = (p.getter?.body ?? .unit) != .unit || (p.getter?.visibility.map { $0 != Visibility(modifiers: p.modifiers) } ?? false)
            property.customSetter = (p.setter?.body ?? .unit) != .unit || (p.setter?.visibility.map { $0 != Visibility(modifiers: p.modifiers) } ?? false)
            if p.delegateExpression != nil {
                let storage = sema.symbols.delegateStorageSymbol(for: symbol) ?? SymbolID(rawValue: -(symbol.rawValue + 50000))
                guard let semantic = sema.symbols.delegateProvideDelegateSymbol(for: symbol).flatMap({ sema.symbols.functionSignature(for: $0)?.returnType }) ?? sema.symbols.propertyType(for: storage) ?? p.delegateExpression.flatMap({ sema.bindings.exprType(for: $0) }) else { throw JVMFrontendError(message: "Missing JVM delegate storage type.", range: p.range) }
                if propertyAnnotationRecords.contains(where: { $0.annotationFQName == "kotlin.jvm.Volatile" && $0.useSiteTarget == "delegate" }) {
                    throw JVMFrontendError(message: "'@Volatile' annotation cannot be used on delegated properties.", range: p.range)
                }
                let delegateTransient = propertyAnnotationRecords.contains { $0.annotationFQName == "kotlin.jvm.Transient" && $0.useSiteTarget == "delegate" }
                var delegateField = JVMField(owner: plan.name, name: name + "$delegate", type: try self.type(semantic), access: 2 | (plan.isObject ? 0 : 16) | (plan.isFacade ? 8 : 0) | (delegateTransient ? 0x80 : 0))
                delegateField.annotations = try annotations(for: symbol, target: "delegate")
                property.delegateField = delegateField
                property.delegateSymbol = symbol
                if needsDelegateToken(symbol) { plan.propertyTokens[symbol] = JVMField(owner: plan.name, name: "$property$" + name, type: .reference("kotlin/reflect/KProperty", nullable: false), access: 0x101A) }
            }
            if var field = property.field {
                if p.modifiers.contains(.const) {
                    guard let initial = p.initializer, case let .constant(constant) = try annotationConstant(initial) else { throw JVMFrontendError(message: "JVM const property requires a primitive or String constant.", range: p.range) }
                    field = JVMField(owner: plan.companionOwner.flatMap { classes[$0]?.name } ?? field.owner,
                                     name: field.name, type: field.type, access: access(p.modifiers) | 0x18)
                    field.constantValue = constant
                }
                field.annotations = try annotations(for: symbol, target: "field")
                field.isDeprecated = try (annotations(for: symbol, target: nil) + annotations(for: symbol, target: "property")).contains { $0.descriptor == "Lkotlin/Deprecated;" }
                property.field = field
            }
            if !(try annotations(for: symbol, target: nil) + annotations(for: symbol, target: "property")).isEmpty {
                property.annotationsMethod = JVMForeignMethod(owner: plan.name, name: getterName + "$annotations", descriptor: "(" + getterParameters.map(\.descriptor).joined() + ")V", parameters: getterParameters, result: .unit, isStatic: true, isInterface: plan.isInterface, isAbstract: false)
            }
            properties[symbol] = property; plan.properties.append((id, p, property))
        }
    }
    func emitClasses() throws -> [JVMClass] {
        var results: [JVMClass] = [], emitted: Set<SymbolID> = []
        // `classes` is fixed by prepareClasses, but anonymous object plans only
        // become eligible while their enclosing bodies are emitted, so re-check
        // eligibility against this pre-sorted order on every pass instead of
        // re-sorting all plans each time.
        let orderedPlans = classes.values.sorted { ($0.isAnonymous ? 1 : 0, $0.name) < ($1.isAnonymous ? 1 : 0, $1.name) }
        // Nominal ownership is fixed after preparation (including plugin
        // companion synthesis). Index direct children once; anonymous body
        // emission can change eligibility, but cannot change their owner.
        var nestedPlansByOwner: [SymbolID: [JVMClassPlan]] = [:]
        for child in classes.values where child.enumParent == nil {
            if let outer = child.outer {
                nestedPlansByOwner[outer, default: []].append(child)
            }
        }
        var firstUnemitted = orderedPlans.startIndex
        while let plan = orderedPlans[firstUnemitted...].first(where: { !emitted.contains($0.symbol) && (!$0.isAnonymous || $0.anonymousSuper != nil) }) {
            emitted.insert(plan.symbol)
            // A blocked anonymous plan must remain in the search range until
            // one of the emitted bodies makes it eligible.
            while firstUnemitted < orderedPlans.endIndex, emitted.contains(orderedPlans[firstUnemitted].symbol) {
                firstUnemitted += 1
            }
            var functions: [JVMFunction] = []
            for (declaration, method) in plan.methods {
                let builder = JVMFunctionBuilder(program: self, declaration: declaration, reference: JVMFunctionReference(name: method.name, parameters: method.parameters, result: method.result), owner: plan)
                guard let symbol = plan.methodSymbols[method.name + method.descriptor], let signature = sema.symbols.functionSignature(for: symbol) else { throw JVMFrontendError(message: "Missing JVM member signature.") }
                builder.functionSymbol = symbol
                builder.semanticSignature = signature
                builder.isStaticBody = method.isStatic
                var body = try describe(builder.build(), signature: signature, parameters: declaration.typeParams)
                if method.isStatic {
                    body.access = access(declaration.modifiers, final: true) | 0x0008
                    body.isSynthetic = false
                }
                let function = try annotated(body, symbol: symbol)
                functions.append(function)
                functions += try jvmOverloads(function, declaration: declaration, symbol: symbol, owner: plan)
            }
            for (propertyID, declaration, property) in plan.properties {
                functions += try emitAccessors(plan, propertyID, declaration, property)
            }
            if plan.isObject { functions.append(try emitObjectConstructor(plan)) }
            if plan.isAnonymous { functions.append(try emitAnonymousConstructor(plan)) }
            if plan.enumParent != nil { functions += try emitEnumEntryConstructors(plan) }
            for (symbol, declaration, primary) in plan.constructors {
                let ctor = try annotated(emitConstructor(plan, symbol, declaration, primary: primary), symbol: symbol)
                functions.append(ctor)
                if declaration.valueParams.contains(where: \.hasDefaultValue) { functions += try defaultConstructorMethods(plan, symbol: symbol, declaration: declaration, original: ctor, primary: primary) }
            }
            for (decl, method) in plan.methods {
                if decl.valueParams.contains(where: \.hasDefaultValue), let symbol = plan.methodSymbols[method.name + method.descriptor] { functions.append(try defaultFunction(symbol: symbol, declaration: decl, plan: plan)) }
            }
            functions += try delegationMethods(plan)
            functions += try nominalMethods(plan, existing: functions)
            functions += try jvmStaticMethods(plan)
            var defaultImpls: JVMClass?
            if plan.isInterface {
                let defaults = effectiveInterfaceMethods(plan).values.filter { !$0.isAbstract }.sorted { jvmMemberKey($0) < jvmMemberKey($1) }
                functions += interfaceDefaultAccessBridges(plan, methods: defaults)
                defaultImpls = defaultImplsClass(for: plan, methods: defaults)
            } else {
                functions += interfaceDefaultForwarders(plan, existing: functions)
            }
            functions += try bridges(plan, functions: functions)
            functions += try collectionDelegationMethods(plan, existing: functions)
            functions += try collectionPropertyAliases(plan, existing: functions)
            functions += try charSequenceInteropMethods(plan, existing: functions)
            var signatures: Set<String> = []
            guard functions.allSatisfy({ signatures.insert($0.reference.name + $0.reference.descriptor).inserted }) else { throw JVMFrontendError(message: "Clashing JVM member/accessor signatures in \(plan.name).") }
            let visibility: UInt16 = plan.modifiers.contains(.private) && !plan.escapesInline ? 0 : 1
            let hasEnumSubclasses = plan.isEnum && classes.values.contains { $0.enumParent == plan.symbol }
            let abstract = plan.modifiers.contains(.abstract) || plan.modifiers.contains(.sealed) ||
                (plan.isEnum && (plan.methods.contains { $0.1.isAbstract } || plan.properties.contains { $0.2.getter.isAbstract || $0.2.setter?.isAbstract == true }))
            let modality: UInt16 = abstract ? 0x0400 : (plan.modifiers.contains(.open) || hasEnumSubclasses || plan.escapesInline ? 0 : 16)
            let access: UInt16 = plan.isInterface ? ((plan.isAnnotation ? 0x2600 : 0x0600) | visibility) : (0x0020 | visibility | modality)
            var result = JVMClass(name: plan.name, superclass: plan.superclass, interfaces: plan.isAnnotation ? ["java/lang/annotation/Annotation"] : plan.interfaces, access: access | (plan.isEnum || plan.enumParent != nil ? 0x4000 : 0), functions: functions, properties: plan.properties.map { $0.2 } + plan.delegatedProperties.map { $0.0 }, modifiers: plan.modifiers)
            result.escapesInline = plan.escapesInline
            try decorateNominal(plan, nestedPlans: nestedPlansByOwner[plan.symbol] ?? [], result: &result)
            result.isAnnotation = plan.isAnnotation; result.isValue = plan.isValue
            result.annotations = try annotations(for: plan.symbol, target: nil)
            result.typeAliases = try aliases(plan.declaration?.nestedTypeAliases ?? plan.interface?.nestedTypeAliases ?? [], owner: plan.symbol)
            if plan.isValue { result.underlyingProperty = plan.declaration?.primaryConstructorParams.first.map { context.interner.resolve($0.name) } }
            if plan.isAnnotation { try decorateAnnotation(plan, result: &result) }
            result.isFunInterface = plan.interface?.isFunInterface == true
            let parameterSymbols = sema.types.nominalTypeParameterSymbols(for: plan.symbol)
            let parameterDeclarations = plan.isAnonymous ? parameterSymbols.map { TypeParamDecl(name: sema.symbols.symbol($0)!.name) } : (plan.declaration?.typeParams ?? plan.interface!.typeParams)
            result.typeParameters = try typeParameters(parameterSymbols, declarations: parameterDeclarations)
            var parentSignatures: [String: String] = [:]
            for parent in sema.symbols.directSupertypes(for: plan.symbol) {
                let source = try className(parent)
                let args = sema.symbols.supertypeTypeArgs(for: plan.symbol, supertype: parent)
                let metadataName = source.hasPrefix("kotlin/jvm/functions/Function") ? source.replacingOccurrences(of: "kotlin/jvm/functions/", with: "kotlin/") : source
                result.kotlinSupertypes.append(.named(metadataName, try args.map(kotlinArgument), nullable: false))
                let id = sema.types.make(.classType(ClassType(classSymbol: parent, args: args)))
                if source == "kotlin/Any" { parentSignatures["java/lang/Object"] = "Ljava/lang/Object;" }
                else { parentSignatures[JVMClasspathIndex.builtinName(source) ?? source] = try signatureType(id) }
            }
            if plan.isJvmRecord {
                result.kotlinSupertypes = [.named("java/lang/Record", [], nullable: false)]
            }
            if plan.isEnum { parentSignatures["java/lang/Enum"] = "Ljava/lang/Enum<L" + plan.name + ";>;" }
            let parents = ([plan.superclass] + plan.interfaces).map { parentSignatures[$0] ?? "L" + $0 + ";" }
            result.genericSignature = (result.typeParameters.isEmpty ? "" : "<" + result.typeParameters.map(\.signature).joined() + ">") + parents.joined()
            results.append(result)
            results += try generatedDeclarations.additionalClasses(for: plan)
            if let defaultImpls { results.append(defaultImpls) }
        }
        return results
    }
}
