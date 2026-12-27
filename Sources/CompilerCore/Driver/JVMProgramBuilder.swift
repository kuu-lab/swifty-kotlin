import Foundation

final class JVMProgramBuilder {
    let context: CompilationContext
    let ast: ASTModule
    let sema: SemaModule
    var classes: [SymbolID: JVMClassPlan] = [:]
    var methodTablesVersion = 0
    var methods: [SymbolID: JVMForeignMethod] = [:] { didSet { methodTablesVersion &+= 1 } }
    var collectionInterfaceMethods: [SymbolID: JVMForeignMethod] = [:] { didSet { methodTablesVersion &+= 1 } }
    var properties: [SymbolID: JVMProperty] = [:]
    var foreignInterfaceDefaultMethodsCache: [SymbolID: [String: (method: JVMForeignMethod, owner: String)]] = [:]
    var facadeName = ""
    var facadePlan: JVMClassPlan?
    var references: [SymbolID: JVMFunctionReference] = [:]
    var jvmComposableFunctions: Set<SymbolID> = []
    var localFunctions: [SymbolID: JVMLocalFunctionPlan] = [:]
    var syntheticFunctions: [String: [JVMFunction]] = [:]
    var interfaceSuperBridges: [String: JVMForeignMethod] = [:]
    var closureClasses: [JVMClass] = []
    private var _exprRangeIndex: [FileID: [(start: Int, end: Int, expr: ExprID)]]?
    var metroFactoryFields: [SymbolID: JVMField] = [:]
    var metroClasses: [JVMClass] = []
    var reifiedHosts: [String: JVMReifiedHost] = [:]
    var functionArities: Set<Int> = []
    var nextClosure = 0
    var needsSuspendCoroutine = false
    var needsSuspendCoroutineUninterceptedOrReturn = false
    var coroutineIntrinsicOwner = ""
    var extensionSymbols: Set<SymbolID> = []
    var inlineDeclarations: [SymbolID: FunDecl] = [:]
    var sourceParameters: [SymbolID: [ValueParamDecl]] = [:]
    var sourceDeclarations: [SymbolID: FunDecl] = [:]
    lazy var declarationIDsBySymbol: [SymbolID: [DeclID]] = {
        sema.bindings.declSymbols.reduce(into: [:]) { result, binding in
            result[binding.value, default: []].append(binding.key)
        }
    }()
    var sourceRangeResultSymbols: Set<SymbolID> = []
    var inlineTypeArguments: [SymbolID: TypeID] = [:]
    var textLibraryMethods: [SymbolID: JVMTextLibraryMethod] = [:] { didSet { methodTablesVersion &+= 1 } }
    var textLibraryProperties: [SymbolID: JVMForeignMethod] = [:]
    var textLibraryFields: [SymbolID: JVMField] = [:]
    /// `kotlin.text.Charsets` members that have no `StandardCharsets` field (UTF_32*); value is the JDK charset name.
    var textLibraryCharsetNames: [SymbolID: String] = [:]
    let platformOperations: [String: JVMPlatformOperation]
    lazy var knownNames = KnownCompilerNames(interner: context.interner)
    var rawAnnotationConstructions: [String: ExprID] = [:]

    private var methodsByOwnerCache: [String: [SymbolID]]?
    private var foreignMethodsByOwnerCache: [String: [JVMForeignMethod]]?
    private var methodOwnerCacheVersion = -1

    func methodSymbolsOwned(by owner: String) -> [SymbolID] {
        rebuildMethodOwnerCachesIfNeeded()
        return methodsByOwnerCache?[owner] ?? []
    }

    func foreignMethodsOwned(by owner: String) -> [JVMForeignMethod] {
        rebuildMethodOwnerCachesIfNeeded()
        return foreignMethodsByOwnerCache?[owner] ?? []
    }

    private func rebuildMethodOwnerCachesIfNeeded() {
        guard methodOwnerCacheVersion != methodTablesVersion else { return }
        var bySymbol: [String: [SymbolID]] = [:]
        for (symbol, method) in methods { bySymbol[method.owner, default: []].append(symbol) }
        methodsByOwnerCache = bySymbol
        var byMethod: [String: [JVMForeignMethod]] = [:]
        for method in methods.values { byMethod[method.owner, default: []].append(method) }
        for method in collectionInterfaceMethods.values { byMethod[method.owner, default: []].append(method) }
        for entry in textLibraryMethods.values { byMethod[entry.method.owner, default: []].append(entry.method) }
        foreignMethodsByOwnerCache = byMethod
        methodOwnerCacheVersion = methodTablesVersion
    }

    init(context: CompilationContext) throws {
        guard let ast = context.ast, let sema = context.sema else {
            throw JVMFrontendError(message: "JVM semantic analysis is unavailable.")
        }
        self.context = context; self.ast = ast; self.sema = sema
        self.platformOperations = context.options.stdlibOnly ? try JVMStdlibCatalog.platformOperations() : [:]
    }

    /// Expressions whose source range lies within `range`, found through a
    /// per-file start-offset index built once. Per-lambda capture analysis runs
    /// for every closure, so rescanning the whole expression arena each time is
    /// quadratic in module size.
    func exprIDs(in range: SourceRange) -> [ExprID] {
        let index = expressionRangeIndex()
        guard let entries = index[range.start.file] else { return [] }
        var lo = 0, hi = entries.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if entries[mid].start < range.start.offset { lo = mid + 1 } else { hi = mid }
        }
        var result: [ExprID] = []
        var i = lo
        while i < entries.count, entries[i].start <= range.end.offset {
            if entries[i].end <= range.end.offset { result.append(entries[i].expr) }
            i += 1
        }
        return result
    }

    private func expressionRangeIndex() -> [FileID: [(start: Int, end: Int, expr: ExprID)]] {
        if let index = _exprRangeIndex { return index }
        var grouped: [FileID: [(start: Int, end: Int, expr: ExprID)]] = [:]
        let arena = ast.arena
        for i in arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            guard let r = arena.exprRange(id) else { continue }
            grouped[r.start.file, default: []].append((r.start.offset, r.end.offset, id))
        }
        var index: [FileID: [(start: Int, end: Int, expr: ExprID)]] = [:]
        index.reserveCapacity(grouped.count)
        for (file, entries) in grouped { index[file] = entries.sorted { $0.start < $1.start } }
        _exprRangeIndex = index
        return index
    }

    func usesLegacyDurationLongMapping() -> Bool {
        !context.options.stdlibOnly && context.options.jvmClasspath.isEmpty
    }

    func type(_ id: TypeID) throws -> JVMValueType {
        let actual = specialized(id)
        noteFunctionTypes(actual)
        if usesLegacyDurationLongMapping(),
           case let .classType(type) = sema.types.kind(of: actual),
           type.nullability == .nonNull,
           sema.symbols.symbol(type.classSymbol)?.fqName == KnownCompilerNames(interner: context.interner).kotlinTimeDurationFQName {
            return .long
        }
        if usesLegacyDurationLongMapping(),
           case let .classType(type) = sema.types.kind(of: actual),
           type.nullability == .nullable,
           sema.symbols.symbol(type.classSymbol)?.fqName == KnownCompilerNames(interner: context.interner).kotlinTimeDurationFQName {
            return .reference("kotlin/time/Duration", nullable: true)
        }
        return try JVMClasspathIndex.type(actual, sema: sema, ctx: context)
    }
    func parameterType(_ id: TypeID) throws -> JVMValueType {
        try type(id).withBoxedUnit
    }
    func hasSourceRangeOperator(_ id: ExprID) -> Bool {
        if let symbol = sema.bindings.callBinding(for: id)?.chosenCallee,
           methods[symbol] != nil || references[symbol] != nil || inlineDeclarations[symbol] != nil {
            return true
        }
        return sema.bindings.identifierSymbol(for: id).map(sourceRangeResultSymbols.contains) ?? false
    }
    /// The declared type without the active inline substitution. Storage that
    /// outlives one instantiation (anonymous object capture fields, shared
    /// mutable-variable cells) is emitted once, so it must erase reified type
    /// parameters to their bounds rather than adopt a call site's argument.
    func erasedType(_ id: TypeID) throws -> JVMValueType {
        noteFunctionTypes(id)
        if usesLegacyDurationLongMapping(),
           case let .classType(type) = sema.types.kind(of: id),
           type.nullability == .nonNull,
           sema.symbols.symbol(type.classSymbol)?.fqName == KnownCompilerNames(interner: context.interner).kotlinTimeDurationFQName {
            return .long
        }
        if usesLegacyDurationLongMapping(),
           case let .classType(type) = sema.types.kind(of: id),
           type.nullability == .nullable,
           sema.symbols.symbol(type.classSymbol)?.fqName == KnownCompilerNames(interner: context.interner).kotlinTimeDurationFQName {
            return .reference("kotlin/time/Duration", nullable: true)
        }
        return try JVMClasspathIndex.type(id, sema: sema, ctx: context)
    }
    func expressionType(_ id: ExprID) throws -> JVMValueType {
        guard let type = sema.bindings.exprType(for: id) else {
            throw JVMFrontendError(message: "JVM expression has no resolved type.", range: ast.arena.exprRange(id))
        }
        let mapped = try self.type(type)
        if mapped == .int, sema.bindings.isFloatingPointRangeExpr(id),
           !sema.bindings.isOpenFloatingPointRangeExpr(id) {
            return .reference("kotlin/ranges/ClosedFloatingPointRange", nullable: false)
        }
        if sema.bindings.isRangeExpr(id), mapped.referenceName == nil {
            if hasSourceRangeOperator(id),
               let callee = sema.bindings.callBinding(for: id)?.chosenCallee,
               let signature = sema.symbols.functionSignature(for: callee),
               let result = try? self.type(signature.returnType), result.referenceName != nil {
                return result
            }
            if sema.bindings.isCharRangeExpr(id) {
                return .reference("kotlin/ranges/CharRange", nullable: false)
            }
            if mapped == .long {
                return .reference("kotlin/ranges/LongRange", nullable: false)
            }
            if mapped == .int {
                return .reference("kotlin/ranges/IntRange", nullable: false)
            }
        }
        return mapped
    }

    func nominalRangeResultType(for symbol: SymbolID, mapped: JVMValueType) -> JVMValueType? {
        guard mapped.referenceName == nil, sema.bindings.isRangeSymbol(symbol) else { return nil }
        if sema.bindings.isCharRangeSymbol(symbol) {
            return .reference("kotlin/ranges/CharRange", nullable: false)
        }
        if sema.bindings.isFloatingPointRangeSymbol(symbol) {
            return .reference("kotlin/ranges/ClosedFloatingPointRange", nullable: false)
        }
        if mapped == .long {
            return .reference("kotlin/ranges/LongRange", nullable: false)
        }
        if mapped == .int {
            return .reference("kotlin/ranges/IntRange", nullable: false)
        }
        return nil
    }
    static func isIdentifier(_ value: String) -> Bool {
        let bytes = value.utf8
        func start(_ b: UInt8) -> Bool { (65...90).contains(b) || (97...122).contains(b) || b == 95 }
        guard let first = bytes.first, start(first) else { return false }
        return bytes.dropFirst().allSatisfy { start($0) || (48...57).contains($0) }
    }

    static func isJvmClassIdentifier(_ value: String) -> Bool {
        let scalars = value.unicodeScalars
        guard let first = scalars.first,
              first.value == 0x5F || first.properties.isIDStart else { return false }
        return scalars.dropFirst().allSatisfy { $0.value == 0x5F || $0.properties.isIDContinue }
    }

    static func isUnqualifiedJvmMethodName(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x2E, 0x3B, 0x5B, 0x2F, 0x3C, 0x3E: return false
            default: continue
            }
        }
        return true
    }

    static func fileJvmPackageOverride(for file: ASTFile, context: CompilationContext) throws -> String? {
        let fqn = ["kotlin", "jvm", "JvmPackageName"].map(context.interner.intern)
        let annotations = file.annotations.filter { annotation in
            guard let sema = context.sema,
                  let symbol = resolveAnnotationSymbol(
                      named: annotation.name, in: file, symbols: sema.symbols, interner: context.interner,
                      types: sema.types, allowGlobalShortNameFallback: false
                  )
            else { return annotation.name == "kotlin.jvm.JvmPackageName" }
            return sema.symbols.symbol(symbol)?.fqName == fqn
        }
        guard !annotations.isEmpty else { return nil }
        guard context.options.stdlibOnly else {
            throw JVMFrontendError(message: "JVM @file:kotlin.jvm.JvmPackageName is supported for owned stdlib sources only.")
        }
        guard annotations.count == 1, let annotation = annotations.first, annotation.useSiteTarget == "file",
              annotation.arguments.count == 1,
              let raw = annotation.arguments.first?.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespacesAndNewlines),
              let data = ("[" + raw + "]").data(using: .utf8),
              let names = try? JSONSerialization.jsonObject(with: data) as? [String],
              names.count == 1, !names[0].isEmpty,
              names[0].components(separatedBy: ".").allSatisfy(isIdentifier)
        else { throw JVMFrontendError(message: "JVM @file:kotlin.jvm.JvmPackageName requires one qualified ASCII package name.") }
        return names[0]
    }

    static func fileIdentity(for file: ASTFile, context: CompilationContext) throws -> (String, String, Bool) {
        guard file.scriptBody.isEmpty else {
            throw JVMFrontendError(message: "JVM source files cannot contain scripts.")
        }
        let filename = URL(fileURLWithPath: context.sourceManager.path(of: file.fileID)).lastPathComponent
        let stem = (filename as NSString).deletingPathExtension
        let package = file.packageFQName.map(context.interner.resolve)
        guard isIdentifier(stem), package.allSatisfy(isIdentifier) else {
            throw JVMFrontendError(message: "JVM M6 requires ASCII identifiers for the source filename and package.")
        }
        var facade = String(stem.prefix(1)).uppercased() + stem.dropFirst() + "Kt"
        let jvmNameFQName = ["kotlin", "jvm", "JvmName"].map(context.interner.intern)
        var jvmNameSpellings: Set<String> = ["kotlin.jvm.JvmName", "JvmName"]
        for imported in file.imports {
            let importPath = imported.path.map(context.interner.resolve).joined(separator: ".")
            if importPath == "kotlin.jvm.JvmName", let name = imported.alias ?? imported.path.last {
                jvmNameSpellings.insert(context.interner.resolve(name))
            } else if importPath == "kotlin.jvm", imported.isWildcard {
                jvmNameSpellings.insert("JvmName")
            } else if importPath == "kotlin.jvm", let alias = imported.alias {
                jvmNameSpellings.insert(context.interner.resolve(alias) + ".JvmName")
            }
        }
        var jvmMultifileSpellings: Set<String> = ["kotlin.jvm.JvmMultifileClass", "JvmMultifileClass"]
        for imported in file.imports {
            let importPath = imported.path.map(context.interner.resolve).joined(separator: ".")
            if importPath == "kotlin.jvm.JvmMultifileClass", let name = imported.alias ?? imported.path.last {
                jvmMultifileSpellings.insert(context.interner.resolve(name))
            } else if importPath == "kotlin.jvm", imported.isWildcard {
                jvmMultifileSpellings.insert("JvmMultifileClass")
            } else if importPath == "kotlin.jvm", let alias = imported.alias {
                jvmMultifileSpellings.insert(context.interner.resolve(alias) + ".JvmMultifileClass")
            }
        }
        let jvmNameAnnotations = file.annotations.filter { annotation in
            guard let sema = context.sema,
                  let symbol = resolveAnnotationSymbol(
                      named: annotation.name, in: file, symbols: sema.symbols, interner: context.interner,
                      types: sema.types, allowGlobalShortNameFallback: false
                  )
            else { return annotation.name == "kotlin.jvm.JvmName" }
            return sema.symbols.symbol(symbol)?.fqName == jvmNameFQName
        }
        guard jvmNameAnnotations.count <= 1 else {
            throw JVMFrontendError(message: "JVM supports one @file:kotlin.jvm.JvmName annotation.")
        }
        if let annotation = jvmNameAnnotations.first {
            guard annotation.useSiteTarget == "file", annotation.arguments.count == 1,
                  let raw = annotation.arguments.first?.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let data = ("[" + raw + "]").data(using: .utf8), let names = try? JSONSerialization.jsonObject(with: data) as? [String],
                  names.count == 1, isIdentifier(names[0]) else {
                throw JVMFrontendError(message: "JVM @file:kotlin.jvm.JvmName requires one constant ASCII identifier.")
            }
            facade = names[0]
        }
        let multifileAnnotations = file.annotations.filter { annotation in
            jvmMultifileSpellings.contains(annotation.name)
        }
        guard multifileAnnotations.count <= 1 else {
            throw JVMFrontendError(message: "JVM supports one @file:kotlin.jvm.JvmMultifileClass annotation.")
        }
        let isMultifileClass = !multifileAnnotations.isEmpty
        if let annotation = multifileAnnotations.first {
            guard !jvmNameAnnotations.isEmpty else {
                throw JVMFrontendError(message: "JVM @file:kotlin.jvm.JvmMultifileClass requires @file:kotlin.jvm.JvmName.")
            }
            guard annotation.useSiteTarget == "file",
                  annotation.name == "kotlin.jvm.JvmMultifileClass" || annotation.name == "JvmMultifileClass",
                  annotation.arguments.isEmpty else {
                throw JVMFrontendError(message: "JVM @file:kotlin.jvm.JvmMultifileClass must be a fully qualified file annotation without arguments.")
            }
        }
        let jvmPackage = try fileJvmPackageOverride(for: file, context: context)?.components(separatedBy: ".") ?? package
        if context.options.stdlibOnly, let expected = context.jvmStdlibProducerFacades[file.fileID] {
            let components = expected.components(separatedBy: "/")
            guard let expectedName = components.last, components.allSatisfy(isIdentifier),
                  Array(components.dropLast()) == jvmPackage else {
                throw JVMFrontendError(message: "Invalid JVM stdlib producer facade " + expected + " for " + filename)
            }
            if !jvmNameAnnotations.isEmpty, facade != expectedName {
                throw JVMFrontendError(message: "JVM stdlib producer facade conflicts with @file:JvmName in " + filename)
            }
            facade = expectedName
        }
        return ((jvmPackage + [facade]).joined(separator: "/"), filename, isMultifileClass)
    }

    private func isMainWithArguments(_ declaration: FunDecl, reference: JVMFunctionReference, symbol: SymbolID) -> Bool {
        guard !reference.isSuspend, reference.descriptor == JVMProgram.launcherDescriptor,
              let signature = sema.symbols.functionSignature(for: symbol),
              let parameter = signature.parameterTypes.first ?? signature.receiverType else { return false }
        let string = sema.types.stringType
        if declaration.valueParams.first?.isVararg == true { return parameter == string }
        guard case let .classType(array) = sema.types.kind(of: parameter), array.nullability == .nonNull else { return false }
        return array.args == [.invariant(string)] || array.args == [.out(string)]
    }

    private func isExpectDeclaration(_ id: DeclID) -> Bool {
        switch ast.arena.decl(id) {
        case let .funDecl(declaration): declaration.modifiers.contains(.expect)
        case let .propertyDecl(declaration): declaration.modifiers.contains(.expect)
        case let .classDecl(declaration): declaration.modifiers.contains(.expect)
        case let .interfaceDecl(declaration): declaration.modifiers.contains(.expect)
        case let .objectDecl(declaration): declaration.modifiers.contains(.expect)
        case let .typeAliasDecl(declaration): declaration.modifiers.contains(.expect)
        default: false
        }
    }

    func build() throws -> JVMProgram {
        func isComputedExtension(_ property: PropertyDecl) -> Bool {
            property.receiverType != nil && property.initializer == nil
                && property.delegateExpression == nil && property.explicitBackingField == nil
        }

        let files = ast.files.filter { context.sourceManager.origin(of: $0.fileID) == .user }.map { file in
            ASTFile(
                fileID: file.fileID, packageFQName: file.packageFQName, imports: file.imports,
                topLevelDecls: file.topLevelDecls.filter { !isExpectDeclaration($0) },
                scriptBody: file.scriptBody, annotations: file.annotations, range: file.range
            )
        }
        guard !files.isEmpty else { throw JVMFrontendError(message: "JVM compilation requires source files.") }
        let names = try files.map { try Self.fileIdentity(for: $0, context: context) }
        let sourcePackages = files.map { $0.packageFQName.map(context.interner.resolve).joined(separator: ".") }
        for file in files where try Self.fileJvmPackageOverride(for: file, context: context) != nil {
            guard file.topLevelDecls.allSatisfy({ id in
                switch ast.arena.decl(id) {
                case .classDecl, .objectDecl: return false
                default: return true
                }
            }) else {
                throw JVMFrontendError(message: "JVM @file:kotlin.jvm.JvmPackageName does not relocate class or object declarations.")
            }
        }
        let sourceGroups = Dictionary(grouping: files.indices, by: { names[$0].0 })
        guard sourceGroups.values.allSatisfy({ Set($0.map { sourcePackages[$0] }).count == 1 }) else {
            throw JVMFrontendError(message: "A shared JVM facade cannot represent different Kotlin source packages.")
        }
        let multifileFacadeNames = Set(sourceGroups.compactMap { name, indices in
            indices.count > 1 && indices.allSatisfy { names[$0].2 } ? name : nil
        })
        if Set(names.map { $0.0 }).count != names.count {
            if context.options.stdlibOnly {
                let repeated = sourceGroups.values.filter { $0.count > 1 }.flatMap { $0 }
                guard repeated.allSatisfy({ index in
                    files[index].topLevelDecls.allSatisfy {
                        guard case let .propertyDecl(property) = ast.arena.decl($0) else { return true }
                        return isComputedExtension(property)
                    }
                }) else {
                    throw JVMFrontendError(message: "A shared stdlib facade supports only computed extension properties.")
                }
            } else {
                guard sourceGroups.values.filter({ $0.count > 1 }).allSatisfy({ indices in
                    indices.allSatisfy { names[$0].2 }
                }) else {
                    throw JVMFrontendError(message: "Duplicate JVM file facade name.")
                }
            }
        }
        facadeName = names[0].0
        coroutineIntrinsicOwner = facadeName
        try prepareTextLibrary()
        try prepareDelegateInterfaces()
        try prepareLazyProperty()
        try prepareCollectionInterfaces()
        try prepareClasses(files.flatMap(\.topLevelDecls))
        try prepareClassDelegates()
        try prepareCollectionDelegationMarkers()
        var plans: [JVMClassPlan?] = []
        var declarationsByFile: [[(FunDecl, JVMFunctionReference, SymbolID)]] = []
        for (index, file) in files.enumerated() {
            facadeName = names[index].0; facadePlan = nil
            let propertyIDs = file.topLevelDecls.filter { if case .propertyDecl = ast.arena.decl($0) { return true }; return false }
            if let first = propertyIDs.first, case let .propertyDecl(property) = ast.arena.decl(first) {
                let c = ClassDecl(range: property.range, name: context.interner.intern(facadeName), modifiers: [], classBodyInitOrder: propertyIDs.indices.map { .property($0) }, memberProperties: propertyIDs)
                let plan = JVMClassPlan(symbol: SymbolID(rawValue: -90000000 - Int32(index)), name: facadeName, declaration: c)
                plan.isFacade = true; facadePlan = plan
                try prepareProperties(plan, ids: propertyIDs)
            }
            guard !classes.values.contains(where: { $0.name == facadeName }) else { throw JVMFrontendError(message: "JVM facade name clashes with a class.") }
            var declarations: [(FunDecl, JVMFunctionReference, SymbolID)] = []
            var signatures: Set<String> = []
            for id in file.topLevelDecls {
                guard case let .funDecl(f) = ast.arena.decl(id) else { continue }
                guard let symbol = sema.bindings.declSymbol(for: id) else { throw JVMFrontendError(message: "Missing JVM function binding.") }
                let ref = try functionReference(f, symbol: symbol, member: false, allowComposable: true)
                guard signatures.insert(ref.name + ref.descriptor).inserted else { throw JVMFrontendError(message: "Duplicate JVM method signature.", range: f.range) }
                var owned = ref; owned.owner = facadeName
                references[symbol] = owned; declarations.append((f, owned, symbol))
            }
            plans.append(facadePlan); declarationsByFile.append(declarations)
        }
        try prepareMetroGraphs()
        var facades: [JVMProgram] = []
        for (index, file) in files.enumerated() {
            facadeName = names[index].0; facadePlan = plans[index]
            let declarations = declarationsByFile[index]
            let mains = declarations.filter { $0.1.name == "main" }
            let hasMain = mains.contains { declaration, reference, symbol in
                declaration.typeParams.isEmpty && reference.result == .unit
                    && (reference.parameters.isEmpty || isMainWithArguments(declaration, reference: reference, symbol: symbol))
            }
            guard mains.isEmpty || hasMain else {
                throw JVMFrontendError(message: "JVM entry point must be fun main(): Unit or fun main(args: Array<String>): Unit.")
            }
            guard Self.isIdentifier(context.options.moduleName) else { throw JVMFrontendError(message: "JVM module name requires an ASCII identifier.") }
            var functions: [JVMFunction] = []
            for (declaration, reference, symbol) in declarations {
                let builder = JVMFunctionBuilder(program: self, declaration: declaration, reference: reference)
                builder.functionSymbol = symbol
                builder.semanticSignature = sema.symbols.functionSignature(for: symbol)
                let function = try annotated(describe(builder.build(), signature: builder.semanticSignature!, parameters: declaration.typeParams), symbol: symbol)
                functions.append(function)
                functions += try jvmOverloads(function, declaration: declaration, symbol: symbol, owner: nil)
            }
            var defaults: [JVMFunction] = []
            for id in file.topLevelDecls {
                if case let .funDecl(f) = ast.arena.decl(id), f.valueParams.contains(where: \.hasDefaultValue),
                   let symbol = sema.bindings.declSymbol(for: id), !jvmComposableFunctions.contains(symbol) { defaults.append(try defaultFunction(symbol: symbol, declaration: f, plan: nil)) }
            }
            var facadeFunctions: [JVMFunction] = []
            if let plan = facadePlan {
                for (propertyID, declaration, property) in plan.properties { facadeFunctions += try emitAccessors(plan, propertyID, declaration, property) }
                if plan.properties.contains(where: { !isComputedExtension($0.1) }) {
                    let b = try nominalBuilder(plan, name: "<clinit>", staticBody: true)
                    for (symbol, field) in plan.propertyTokens.sorted(by: { $0.value.name < $1.value.name }) {
                        let property = properties[symbol]!
                        b.instructions.append(.putStatic(field, try b.convert(b.propertyToken(name: property.name, owner: plan.name, signature: property.getter.name + property.getter.descriptor, topLevel: true, mutable: property.setter != nil), to: field.type)))
                    }
                    let placeholder = try b.constant(.null, .reference("java/lang/Object", nullable: true))
                    try emitInitializers(plan, builder: b, object: placeholder)
                    if !b.terminated { b.instructions.append(.returnValue(nil)) }
                    var initializer = b.finish(); initializer.access = 8; facadeFunctions.append(initializer)
                }
            }
            let allFunctions = functions + defaults + facadeFunctions
            var emittedSignatures: Set<String> = []
            guard allFunctions.allSatisfy({ emittedSignatures.insert(($0.jvmName ?? $0.reference.name) + $0.reference.descriptor).inserted }) else {
                throw JVMFrontendError(message: "Clashing JVM top-level method signatures.")
            }
            var output = JVMProgram(internalClassName: facadeName, sourceFileName: names[index].1, functions: allFunctions, hasMain: hasMain, moduleName: context.options.moduleName)
            output.properties = facadePlan?.properties.map { $0.2 } ?? []
            output.extraFields = (facadePlan?.properties.compactMap { $0.2.delegateField } ?? []) + (facadePlan.map { Array($0.propertyTokens.values).sorted { $0.name < $1.name } } ?? [])
            if try Self.fileJvmPackageOverride(for: file, context: context) != nil {
                // Preserve the Kotlin package as internal file-facade metadata; the annotation has source retention.
                output.annotations.append(JVMAnnotation(
                    descriptor: "Lkotlin/jvm/JvmPackageName;",
                    values: [("kotlinSourcePackage", .constant(.string(sourcePackages[index])))],
                    visible: false
                ))
            }
            output.typeAliases = try aliases(file.topLevelDecls.compactMap { if case let .typeAliasDecl(alias) = ast.arena.decl($0) { return alias }; return nil }, package: file.packageFQName)
            facades.append(output)
        }
        guard facades.filter(\.hasMain).count <= 1 else { throw JVMFrontendError(message: "Multiple JVM entry points in one module.") }
        if context.options.stdlibOnly || !multifileFacadeNames.isEmpty {
            var merged: [JVMProgram] = []
            for facade in facades {
                let shouldMerge = context.options.stdlibOnly || multifileFacadeNames.contains(facade.internalClassName)
                if shouldMerge, let index = merged.firstIndex(where: { $0.internalClassName == facade.internalClassName }) {
                    let existing = merged[index]
                    var combined = JVMProgram(
                        internalClassName: existing.internalClassName,
                        sourceFileName: existing.hasMain || !facade.hasMain ? existing.sourceFileName : facade.sourceFileName,
                        functions: existing.functions + facade.functions,
                        hasMain: existing.hasMain || facade.hasMain,
                        moduleName: existing.moduleName,
                        classes: existing.classes + facade.classes
                    )
                    combined.stdlibRequirements = existing.stdlibRequirements + facade.stdlibRequirements
                    combined.properties = existing.properties + facade.properties
                    combined.extraFields = existing.extraFields + facade.extraFields
                    combined.annotations = existing.annotations + facade.annotations
                    combined.typeAliases = existing.typeAliases + facade.typeAliases
                    merged[index] = combined
                } else { merged.append(facade) }
            }
            facades = merged
        }
        if let main = facades.firstIndex(where: \.hasMain), main != 0 { facades.swapAt(0, main) }
        facadeName = facades[0].internalClassName
        var emittedClasses = try emitClasses()
        for i in emittedClasses.indices {
            emittedClasses[i] = addingSyntheticMethods(emittedClasses[i])
            if let plan = classes.values.first(where: { $0.name == emittedClasses[i].name }), let site = sema.symbols.symbol(plan.symbol)?.declSite {
                emittedClasses[i].sourceFileName = URL(fileURLWithPath: context.sourceManager.path(of: site.start.file)).lastPathComponent
            }
        }
        emittedClasses += try repeatableContainers()
        if context.options.stdlibOnly { functionArities.insert(0) }
        emittedClasses += metroClasses + closureClasses + functionRuntime() + enumRuntime() + reifiedHostClasses()
        var output = facades.removeFirst()
        syntheticFunctions[coroutineIntrinsicOwner, default: []] += coroutineIntrinsics()
        output.functions += (syntheticFunctions[output.internalClassName] ?? [])
        for facade in facades {
            var type = JVMClass(name: facade.internalClassName, superclass: "java/lang/Object", interfaces: [], access: 0x31, functions: facade.functions + (syntheticFunctions[facade.internalClassName] ?? []), properties: facade.properties)
            type.isFileFacade = true; type.sourceFileName = facade.sourceFileName
            type.extraFields = facade.extraFields; type.typeAliases = facade.typeAliases
            type.annotations += facade.annotations.filter { $0.descriptor == "Lkotlin/jvm/JvmPackageName;" }
            emittedClasses.append(type)
        }
        let generatedNames = [output.internalClassName] + emittedClasses.map(\.name)
        guard Set(generatedNames).count == generatedNames.count else {
            let duplicates = Dictionary(grouping: generatedNames, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted().joined(separator: ", ")
            throw JVMFrontendError(message: "JVM generated class name clashes with a source class or facade: " + duplicates)
        }
        for classIndex in emittedClasses.indices {
            let functions = emittedClasses[classIndex].functions
            let signatures = functions.map { $0.reference.name + $0.reference.descriptor }
            guard Set(signatures).count == signatures.count else {
                let dups = Dictionary(grouping: signatures, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted().joined(separator: ", ")
                throw JVMFrontendError(message: "Clashing JVM function/accessor signatures in " + emittedClasses[classIndex].name + ": " + dups)
            }
        }
        do {
            let signatures = output.functions.map { $0.reference.name + $0.reference.descriptor }
            guard Set(signatures).count == signatures.count else { throw JVMFrontendError(message: "Clashing JVM function/accessor signatures.") }
        }
        output.classes = emittedClasses
        if context.options.stdlibOnly { output.stdlibRequirements = stdlibRequirements() }
        return try lowerUnsignedConversions(lowerValueCoroutineReturns(lowerCoroutines(lowerNominalAccess(lowerValueClasses(output)))))
    }
}

final class JVMFunctionBuilder {
    struct Local { let value: JVMValue; let mutable: Bool; var cell: JVMValue? = nil; var functionType: FunctionType? = nil; var symbol: SymbolID? = nil; var delegateSymbol: SymbolID? = nil; var lateName: String? = nil; var deferredInitialization = false; var numericBoxingOrigin: JVMValue? = nil }
    struct LoopFrame {
        let label: InternedString?
        let exit: Int
        let next: Int
        let allocationDepth: Int
    }
    let program: JVMProgramBuilder
    let declaration: FunDecl
    let reference: JVMFunctionReference
    let owner: JVMClassPlan?
    var thisValue: JVMValue?
    var extensionValue: JVMValue?
    var activeComposer: JVMValue?
    var semanticSignature: FunctionSignature?
    var functionSymbol: SymbolID?
    var leadingCaptureCount = 0
    var parameterInputs: [JVMValue]?
    var isStaticBody = false
    var isSuspendBody = false
    var definitelyNotNullParameterSlots: Set<Int> = []
    var lambdaID: ExprID?
    var reifiedRuntimeTokens: [SymbolID: ReifiedRuntimeToken] = [:]
    var inlineArguments: [InternedString: InlineLambda] = [:]
    var inlineReturns: [InlineReturn] = []
    var inlineStack: [SymbolID: Int] = [:]
    var contextualReceivers: [SymbolID: JVMValue] = [:]
    var contextArguments: [(type: TypeID, value: JVMValue)] = []
    var backingProperty: JVMProperty?
    var beforeDelegation = false
    var initializingObject = false
    var context: CompilationContext { program.context }
    var arena: ASTArena { program.ast.arena }
    var locals: [JVMValue] = []
    var instructions: [JVMInstruction] = []
    var scopes: [[InternedString: Local]] = [[:]]
    var loops: [LoopFrame] = []
    var pendingAllocations: [JVMValue] = []
    var handlers: [JVMExceptionHandler] = []
    struct FinallyFrame {
        let body: ExprID
        let scopes: [[InternedString: Local]]
        let loops: [LoopFrame]
        let regionDepth: Int
        let dispatch: JVMValue?
        let receiver: JVMValue?
        let contexts: [SymbolID: JVMValue]
        let arguments: [InternedString: InlineLambda]
        let returns: [InlineReturn]
        let lambda: ExprID?
    }
    var finalizers: [FinallyFrame] = []
    var activeRegions: [(start: Int?, segments: [(Int, Int)])] = []
    var evaluatedOperands: [ExprID: JVMValue] = [:]
    var tailrecEntry: Int?
    var tailrecCalls: Set<ExprID> = []
    var tailrecParameters: [JVMValue] = []
    var nextSlot = 0
    var nextLabel = 0
    var terminated = false

    init(program: JVMProgramBuilder, declaration: FunDecl, reference: JVMFunctionReference, owner: JVMClassPlan? = nil) {
        self.program = program; self.declaration = declaration; self.reference = reference; self.owner = owner
    }
    func fail(_ message: String, _ id: ExprID? = nil) -> JVMFrontendError {
        JVMFrontendError(message: message, range: id.flatMap(arena.exprRange) ?? declaration.range)
    }
    var currentEnclosingMethod: JVMEnclosingMethod {
        JVMEnclosingMethod(
            owner: owner?.name ?? program.facadeName,
            name: reference.name,
            descriptor: reference.descriptor
        )
    }
    func value(_ type: JVMValueType) throws -> JVMValue {
        guard type != .unit else { throw fail("JVM local-variable slot limit exceeded or Unit used as a value.") }
        guard case let .allocated(newNextSlot) = LeanLocalSlotPlanner.decide(nextSlot: nextSlot, width: type.width) else { throw fail("JVM local-variable slot limit exceeded or Unit used as a value.") }
        let result = JVMValue(slot: nextSlot, type: type)
        nextSlot = newNextSlot; locals.append(result)
        return result
    }
    func isDefinitelyNotNullTypeParameter(_ type: TypeID) -> Bool {
        guard case let .intersection(parts) = program.sema.types.kind(of: type),
              parts.count == 2,
              parts.contains(where: { program.sema.types.kind(of: $0) == .any(.nonNull) })
        else { return false }
        return parts.contains { part in
            if case .typeParam = program.sema.types.kind(of: part) { return true }
            return false
        }
    }
    func label() -> Int { defer { nextLabel += 1 }; return nextLabel }
    func mark(_ label: Int) { instructions.append(.label(label)); terminated = false }
    func jump(_ label: Int) { instructions.append(.jump(label)); terminated = true }
    func lookup(_ name: InternedString) throws -> Local {
        for scope in scopes.reversed() { if let local = scope[name] { return local } }
        if program.hasUnsupportedSerializableClass(named: name) {
            throw fail("The JVM backend does not generate a serializer for @Serializable class \(context.interner.resolve(name)); it supports non-generic classes whose serializable properties are all primary constructor properties of Boolean, Byte, Short, Char, Int, Long, Float, Double or String (nullable allowed) with literal defaults.")
        }
        throw fail("JVM local variable is not in scope: \(context.interner.resolve(name)).")
    }
    func requireValue(_ id: ExprID) throws -> JVMValue {
        let result = try expression(id)
        if terminated { throw JVMTerminatedExpression() }
        if result == nil,
           program.sema.bindings.exprType(for: id) == program.sema.types.unitType || (try? program.expressionType(id)) == .unit {
            program.functionArities.insert(0)
            let unit: JVMValueType = .reference("kotlin/Unit", nullable: false), result = try value(unit)
            instructions.append(.getStatic(JVMField(owner: "kotlin/Unit", name: "INSTANCE", type: unit, access: 0x19), result))
            return result
        }
        guard let result else {
            throw fail("JVM value expression does not produce a supported value.", id)
        }
        return result
    }
    func localStorageType(_ semantic: TypeID) throws -> JVMValueType {
        let type = try program.type(semantic)
        if type == .unit {
            program.functionArities.insert(0)
            return .reference("kotlin/Unit", nullable: false)
        }
        return type
    }
    func erasedLocalStorageType(_ semantic: TypeID) throws -> JVMValueType {
        let type = try program.erasedType(semantic)
        if type == .unit {
            program.functionArities.insert(0)
            return .reference("kotlin/Unit", nullable: false)
        }
        return type
    }
    func convert(_ source: JVMValue, to type: JVMValueType) throws -> JVMValue {
        if source.type == type { return source }
        if !context.options.stdlibOnly {
            if source.type.referenceName == "kotlin/time/Duration", type == .long {
                let result = try value(.long)
                instructions.append(.foreignCall(JVMForeignMethod(owner: "kotlin/time/Duration", name: "unbox-impl", descriptor: "()J", parameters: [], result: .long, isStatic: false, isInterface: false, isAbstract: false), receiver: source, arguments: [], result: result))
                return result
            }
            if source.type == .long, type.referenceName == "kotlin/time/Duration" {
                let result = try value(type)
                instructions.append(.foreignCall(JVMForeignMethod(owner: "kotlin/time/Duration", name: "box-impl", descriptor: "(J)Lkotlin/time/Duration;", parameters: [.long], result: type, isStatic: true, isInterface: false, isAbstract: false), receiver: nil, arguments: [source], result: result))
                return result
            }
        }
        if let name = source.type.referenceName, let carrier = context.jvmImports?.importedValueCarrier(for: source.type),
           carrier.descriptor == type.descriptor {
            return try jdkCall(name, "unbox-impl", [], carrier, receiver: source, resolved: type)!
        }
        if let name = type.referenceName, let carrier = context.jvmImports?.importedValueCarrier(for: type),
           carrier.descriptor == source.type.descriptor {
            return try jdkCall(name, "box-impl", [carrier], type, arguments: [source])!
        }
        if source.type.referenceName != nil, type.isNumeric,
           let carrier = source.type.numericCarrier, carrier != type {
            // Unbox the actual wrapper before widening; casting Byte to
            // Integer (or Float to Double) would fail at runtime.
            return try convert(convert(source, to: carrier), to: type)
        }
        guard (source.type.isNumeric && type.isNumeric) || (source.type.referenceName != nil && type.referenceName != nil) || (type.referenceName != nil && source.type != .unit) || (source.type.referenceName != nil && (type.isNumeric || type == .boolean)) else { throw fail("Unsupported JVM value conversion.") }
        let result = try value(type); instructions.append(.copy(source, result)); return result
    }
    func constant(_ constant: JVMConstant, _ type: JVMValueType) throws -> JVMValue {
        let result = try value(type); instructions.append(.constant(constant, result)); return result
    }
    func prepareParameters() throws {
        if let owner, !isStaticBody { thisValue = try value(.reference(owner.name, nullable: false)) }
        var parameters = Array(reference.parameters.dropFirst(leadingCaptureCount))
        var supplied = parameterInputs
        guard supplied == nil || supplied!.count == parameters.count else { throw fail("JVM prepared parameter count mismatch.") }
        if declaration.receiverType != nil {
            guard let first = parameters.first else { throw fail("Missing JVM extension receiver.") }
            extensionValue = try supplied == nil ? value(first) : supplied!.removeFirst()
            parameters.removeFirst()
        }
        let contextParameterCount = semanticSignature?.contextParameterTypes.count ?? 0
        guard contextParameterCount == declaration.contextReceivers.count,
              declaration.contextReceivers.allSatisfy({ $0.isContextParameter && $0.name != nil }),
              parameters.count >= contextParameterCount else {
            throw fail("Unsupported JVM context parameter declaration.")
        }
        for index in 0..<contextParameterCount {
            let type = parameters.removeFirst()
            let value = try supplied == nil ? value(type) : supplied!.removeFirst()
            let contextParameter = declaration.contextReceivers[index]
            guard let name = contextParameter.name,
                  let signature = semanticSignature,
                  signature.contextParameterSymbols.indices.contains(index) else {
                throw fail("Missing JVM context parameter binding.")
            }
            let symbol = signature.contextParameterSymbols[index]
            scopes[0][name] = Local(value: value, mutable: false, symbol: symbol)
            contextualReceivers[symbol] = value
        }
        if let owner, let thisValue {
            contextualReceivers[owner.symbol] = thisValue
            contextualReceivers[SyntheticSymbolScheme.receiverParameterSymbol(for: owner.symbol)] = thisValue
        }
        if let functionSymbol, let receiver = extensionValue ?? thisValue { contextualReceivers[SyntheticSymbolScheme.receiverParameterSymbol(for: functionSymbol)] = receiver }
        for (i, pair) in zip(declaration.valueParams, parameters).enumerated() {
            let (param, type) = pair
            var local = Local(value: try supplied?[i] ?? value(type), mutable: false)
            if let signature = semanticSignature,
               signature.parameterTypes.indices.contains(i),
               isDefinitelyNotNullTypeParameter(signature.parameterTypes[i]) {
                definitelyNotNullParameterSlots.insert(local.value.slot)
            }
            if let signature = semanticSignature, signature.parameterTypes.indices.contains(i), case let .functionType(f) = program.sema.types.kind(of: signature.parameterTypes[i]) { local.functionType = f }
            if let signature = semanticSignature, signature.valueParameterSymbols.indices.contains(i) { local.symbol = signature.valueParameterSymbols[i] }
            scopes[0][param.name] = local
        }
        if let owner, isStaticBody, owner.isObject,
           let functionSymbol, program.isJvmStatic(functionSymbol) {
            thisValue = try singleton(owner)
        }
        if let owner, isStaticBody, let thisValue {
            contextualReceivers[owner.symbol] = thisValue
            contextualReceivers[SyntheticSymbolScheme.receiverParameterSymbol(for: owner.symbol)] = thisValue
            if let functionSymbol, extensionValue == nil {
                contextualReceivers[SyntheticSymbolScheme.receiverParameterSymbol(for: functionSymbol)] = thisValue
            }
        }
        if reference.name != "<init>" && !isStaticBody { try prepareEnclosingInstances() }
    }
    func finish(abstract: Bool = false, constructor: Bool = false) -> JVMFunction {
        var function = JVMFunction(reference: reference, isPrivate: declaration.modifiers.contains(.private), locals: locals, parameterCount: reference.parameters.count + (owner == nil || isStaticBody ? 0 : 1), instructions: instructions, parameterNames: declaration.valueParams.map { context.interner.resolve($0.name) }, isInternal: declaration.modifiers.contains(.internal))
        function.definitelyNotNullParameterSlots = definitelyNotNullParameterSlots
        function.owner = owner?.name ?? program.facadeName
        if let owner {
            function.access = program.access(declaration.modifiers, final: !owner.isInterface && !constructor && program.memberFinal(declaration.modifiers)) | (abstract ? 0x0400 : 0)
        }
        // Public synthetic helpers remain accessible when a consuming Kotlin
        // compiler moves an inline function's closure allocation to another package.
        if isStaticBody { function.access = 0x1009; function.isSynthetic = true }
        function.isSuspend = declaration.isSuspend || isSuspendBody
        function.isInline = declaration.isInline
        let semanticFlags = functionSymbol.flatMap { program.sema.symbols.symbol($0)?.flags }
        function.isOperator = declaration.modifiers.contains(.operator) || semanticFlags?.contains(.operatorFunction) == true
        function.isInfix = declaration.modifiers.contains(.infix) || semanticFlags?.contains(.infixFunction) == true
        function.parameterDefaultFlags = declaration.valueParams.map(\.hasDefaultValue)
        // This backend retains crossinline callbacks as function objects.
        // Export that physical requirement as noinline so Kotlin's bytecode
        // inliner does not erase an object passed to a lifted lambda helper.
        function.parameterRequiresNoinline = declaration.valueParams.map { $0.isCrossinline || $0.isNoinline }
        if activeComposer != nil && declaration.valueParams.contains(where: \.hasDefaultValue) {
            function.checksParameters = false
        }
        function.handlers = handlers
        function.isConstructor = constructor; function.isAbstract = abstract
        return function
    }
    func build() throws -> JVMFunction {
        try prepareParameters()
        if declaration.modifiers.contains(.abstract) || (owner?.isInterface == true && declaration.body == .unit) { return finish(abstract: true) }
        if let mask = try beginComposableBody() {
            let inputs = declaration.valueParams.map { scopes[0][$0.name]!.value }
            for parameter in declaration.valueParams {
                scopes[0].removeValue(forKey: parameter.name)
            }
            try program.applyDefaults(self, parameters: declaration.valueParams, inputs: inputs, masks: [mask])
        }
        try prepareTailrec()
        scopes.append([:])
        switch declaration.body {
        case let .block(statements, _):
            for statement in statements where !terminated { _ = try expression(statement, discarded: true) }
        case let .expr(id, _):
            let result = try expression(id, discarded: reference.result == .unit)
            if !terminated {
                if reference.result == .unit { instructions.append(.returnValue(nil)) }
                else {
                    guard let result else { throw fail("JVM function must return a value.", id) }
                    instructions.append(.returnValue(try convert(result, to: reference.result)))
                }
                terminated = true
            }
        case .unit: throw fail("JVM functions require a body.")
        }
        if !terminated {
            guard reference.result == .unit else { throw fail("JVM non-Unit function must return on every path.") }
            instructions.append(.returnValue(nil))
        }
        finishComposableBody()
        return finish()
    }

    func rawExpression(_ id: ExprID, discarded: Bool = false) throws -> JVMValue? {
        if program.sema.bindings.stdlibSpecialCallKinds[id] == .contract { return nil }
        guard let expr = arena.expr(id) else { throw fail("Missing JVM expression.", id) }
        if let constant = try widenedIntegerConstantExpression(id, expr: expr) { return constant }
        switch expr {
        case let .inExpr(lhs, rhs, _), let .notInExpr(lhs, rhs, _):
            let container = try requireValue(rhs), element = try requireValue(lhs)
            let saved = evaluatedOperands
            evaluatedOperands[rhs] = container; evaluatedOperands[lhs] = element
            defer { evaluatedOperands = saved }
            let args = [CallArgument(expr: lhs)]
            let call: JVMIntrinsicResult?
            if unsignedArrayCollectionOverride(rhs, id: id) {
                call = try intrinsicMember(rhs, name: context.interner.intern("contains"), args: args, id: id)
            } else {
                call = try inlineCall(args, receiver: rhs, id: id) ?? sourceCall(args, receiver: rhs, id: id) ?? textLibraryCall(args, receiver: rhs, id: id) ?? intrinsicMember(rhs, name: context.interner.intern("contains"), args: args, id: id)
            }
            guard let result = call?.value else { throw fail("Unsupported JVM membership receiver.", id) }
            if case .notInExpr = expr { let negated = try value(.boolean); instructions.append(.unary(.not, result, negated)); return negated }
            return result
        case .objectLiteral: return try anonymousObject(id)
        case let .whenExpr(subject, branches, fallback, _): return try whenExpression(id, subject: subject, branches: branches, fallback: fallback, discarded: discarded)
        case let .destructuringDecl(names, mutable, initializer, _): try destructuring(id, names: names, mutable: mutable, initializer: initializer); return nil
        case let .intLiteral(number, _):
            let type = try program.expressionType(id)
            if type == .long { return try constant(.long(number), .long) }
            guard let n = Int32(exactly: number), [.int, .byte, .short].contains(type) else { throw fail("JVM Int literal is out of range.", id) }
            return try constant(.int(n), type)
        case let .charLiteral(scalar, _): return try constant(.int(Int32(scalar)), .char)
        case let .uintLiteral(number, _), let .ulongLiteral(number, _):
            let type = try program.expressionType(id)
            return try constant(type == .ulong ? .long(Int64(bitPattern: number)) : .int(Int32(truncatingIfNeeded: number)), type)
        case let .longLiteral(number, _): return try constant(.long(number), .long)
        case let .floatLiteral(number, _): return try constant(.float(Float(number)), .float)
        case let .doubleLiteral(number, _): return try constant(.double(number), .double)
        case let .boolLiteral(b, _): return try constant(.boolean(b), .boolean)
        case .nullLiteral: return try constant(.null, .reference("java/lang/Object", nullable: true))
        case let .nullAssert(operand, _):
            let source = try requireValue(operand)
            guard source.type.referenceName != nil else { return source }
            let target = try program.expressionType(id)
            let nonNull = label()
            let null = try constant(.null, source.type), check = try value(.boolean)
            instructions.append(.referenceCompare(.equal, source, null, check))
            instructions.append(.jumpIfFalse(check, nonNull))
            instructions.append(.throwValue(try constructJDK("java/lang/NullPointerException")))
            terminated = true
            mark(nonNull)
            return try convert(source, to: target)
        case let .stringTemplate(parts, _): return try constantFoldedText(id) ?? stringTemplate(parts)
        case let .stringLiteral(s, _): return try constant(.string(context.interner.resolve(s)), .string)
        case .thisRef, .superRef:
            if case let .superRef(_, label, _) = expr, label != nil,
               let symbol = program.sema.bindings.identifierSymbol(for: id), let owner,
               symbol != owner.symbol,
               symbol != SyntheticSymbolScheme.receiverParameterSymbol(for: owner.symbol)
            {
                throw fail("Unsupported JVM labeled super call to an outer class.", id)
            }
            if case .thisRef = expr {
                let bound = program.sema.bindings.identifierSymbol(for: id).flatMap { contextualReceivers[$0] }
                if let receiver = bound ?? extensionValue {
                    return try convert(receiver, to: program.expressionType(id).withBoxedUnit)
                }
            }
            guard !beforeDelegation, let thisValue else { throw fail("JVM this/super requires an initialized instance.", id) }
            if case .thisRef = expr { return try convert(thisValue, to: program.expressionType(id).withBoxedUnit) }
            return thisValue
        case let .nameRef(name, _):
            if let composer = try readCurrentComposer(id) { return composer }
            if let value = try nominalValue(id) { return value }
            if let symbol = program.sema.bindings.identifierSymbol(for: id),
               program.sema.symbols.symbol(symbol)?.fqName == KnownCompilerNames(interner: context.interner).kotlinUnitFQName {
                program.functionArities.insert(0)
                let type: JVMValueType = .reference("kotlin/Unit", nullable: false), result = try value(type)
                instructions.append(.getStatic(JVMField(owner: "kotlin/Unit", name: "INSTANCE", type: type, access: 0x19), result))
                return result
            }
            if let symbol = program.sema.bindings.identifierSymbol(for: id),
               program.sema.symbols.symbol(symbol)?.fqName == KnownCompilerNames(interner: context.interner).kotlinCoroutinesEmptyCoroutineContextFQName {
                let type: JVMValueType = .reference("kotlin/coroutines/EmptyCoroutineContext", nullable: false), result = try value(type)
                instructions.append(.getStatic(JVMField(owner: "kotlin/coroutines/EmptyCoroutineContext", name: "INSTANCE", type: type, access: 0x19), result))
                return result
            }
            if !scopes.contains(where: { $0[name] != nil }),
               let property = reflectionHierarchyPropertyName(at: id, spelling: name) {
                let receiver: JVMValue
                if let boundProperty = propertyBinding(id) {
                    receiver = try implicitPropertyReceiver(boundProperty, at: id)
                } else if let extensionReceiver = implicitExtensionReceiver(id) {
                    receiver = extensionReceiver
                } else {
                    receiver = try instance(id)
                }
                if let result = try reflectionHierarchyPropertyValue(
                    property, receiver: receiver, resolved: program.expressionType(id)
                ) { return result }
            }
            if let property = backingProperty, context.interner.resolve(name) == "field", !scopes.contains(where: { $0[name] != nil }) {
                guard let field = property.field else { throw fail("JVM accessor has no backing field.", id) }
                let result = try value(field.type)
                if property.getter.isStatic { instructions.append(.getStatic(field, result)) }
                else { instructions.append(.getField(field, thisValue!, result)) }; return result
            }
            if let result = try implicitReceiverProperty(id, name: name) { return result }
            if !scopes.contains(where: { $0[name] != nil }), let result = try implicitEnumProperty(id) { return result }
            if !scopes.contains(where: { $0[name] != nil }), let property = propertyBinding(id) {
                if let literal = property.field?.constantValue { return try constant(literal, property.type) }
                return try convert(readProperty(property, receiver: implicitPropertyReceiver(property, at: id), at: id, special: false), to: program.expressionType(id))
            }
            if !scopes.contains(where: { $0[name] != nil }), let result = try textLibraryProperty(id) { return result }
            // Snapshot reads before evaluating later operands/arguments, which
            // may mutate the same source variable (for example f(x, x++)).
            let binding = try lookup(name)
            let local = try readLocal(binding)
            if let symbol = binding.symbol, program.sema.composableFunctionParameters.contains(symbol) {
                return local
            }
            let type = try program.expressionType(id)
            return type == .unit ? local : try convert(local, to: type)
        case .localFunDecl:
            try localFunction(id); return nil
        case let .localNominalDecl(declaration, _):
            guard let symbol = program.sema.bindings.declSymbol(for: declaration),
                  let plan = program.classes[symbol] else {
                throw fail("Missing JVM local class declaration.", id)
            }
            if plan.enclosingMethod == nil { plan.enclosingMethod = currentEnclosingMethod }
            return nil
        case let .localDecl(name, mutable, annotation, initializer, delegated, late, _):
            if delegated || late { try specialLocal(id, name: name, mutable: mutable, initializer: initializer, delegated: delegated, late: late); return nil }
            guard scopes[scopes.count - 1][name] == nil else { throw fail("JVM locals require a unique name in their scope.", id) }
            let symbol = program.sema.bindings.identifierSymbol(for: id)
            if let symbol, let initializer, program.hasSourceRangeOperator(initializer) {
                program.sourceRangeResultSymbols.insert(symbol)
            }
            let semanticType = symbol.flatMap { program.sema.symbols.propertyType(for: $0) }
                ?? initializer.flatMap { program.sema.bindings.exprType(for: $0) }
            let declaredType: JVMValueType?
            if annotation != nil {
                guard let type = semanticType else { throw fail("Missing JVM local type binding.", id) }
                declaredType = try localStorageType(type)
            } else if let semanticType, case .functionType = program.sema.types.kind(of: semanticType) {
                declaredType = try localStorageType(semanticType)
            } else { declaredType = nil }
            let initial = try initializer.map { try requireValue($0) }
            guard let storageType = declaredType ?? initial?.type else { throw fail("Missing JVM local type binding.", id) }
            let local = try value(storageType)
            if let initial { instructions.append(.copy(try convert(initial, to: local.type), local)) }
            var binding = Local(value: local, mutable: mutable)
            binding.symbol = symbol
            if !mutable, local.type.referenceName == "java/lang/Comparable",
               let initial, initial.type.isNumeric {
                binding.numericBoxingOrigin = initial
            }
            binding.deferredInitialization = initial == nil && !mutable
            if mutable || (initializer == nil && symbol.map { program.sema.bindings.isContractCallsInPlaceInitializedSymbol($0) } == true) {
                let element = try binding.symbol.flatMap { program.sema.bindings.capturedLocalType(for: $0) }.map { try erasedLocalStorageType($0) } ?? local.type
                let cell = try value(.reference("[" + element.descriptor, nullable: false)), count = try constant(.int(1), .int), index = try constant(.int(0), .int)
                instructions.append(.newArray(element, count: count, result: cell))
                if initial != nil { instructions.append(.arraySet(cell, index, local)) }
                binding.cell = cell
            }
            if let semantic = semanticType ?? initializer.flatMap({ program.sema.bindings.exprType(for: $0) }), case let .functionType(f) = program.sema.types.kind(of: semantic) { binding.functionType = f }
            scopes[scopes.count - 1][name] = binding
            return nil
        case let .localAssign(name, rhs, _):
            if let property = backingProperty, context.interner.resolve(name) == "field", !scopes.contains(where: { $0[name] != nil }) {
                guard let field = property.field else { throw fail("Missing JVM backing field.", id) }
                let result = try convert(requireValue(rhs), to: field.type)
                instructions.append(property.getter.isStatic ? .putStatic(field, result) : .putField(field, thisValue!, result)); return nil
            }
            if !scopes.contains(where: { $0[name] != nil }), let property = propertyBinding(id) {
                let object = try instance(id), result = try requireValue(rhs)
                try writeProperty(property, receiver: object, value: result, at: id, initializing: reference.name == "<init>" || initializingObject)
                return nil
            }
            let local = try lookup(name)
            guard local.mutable || local.deferredInitialization else { throw fail("Cannot reassign JVM val.", id) }
            let result = try convert(requireValue(rhs), to: local.value.type)
            try writeLocal(local, result)
            return arena.incrementDecrementReturnsValue(id) ? result : nil
        case let .compoundAssign(op, name, rhs, _):
            if let property = backingProperty, context.interner.resolve(name) == "field", !scopes.contains(where: { $0[name] != nil }) {
                guard let field = property.field else { throw fail("Missing JVM backing field.", id) }
                let left = try value(field.type)
                instructions.append(property.getter.isStatic ? .getStatic(field, left) : .getField(field, thisValue!, left))
                if let call = try resolvedCompoundCall(op, receiver: left, rhs: rhs, id: id) {
                    if !call.mutatesReceiver, let result = call.value, !terminated {
                        let converted = try convert(result, to: field.type)
                        instructions.append(property.getter.isStatic ? .putStatic(field, converted) : .putField(field, thisValue!, converted))
                    }
                    return nil
                }
                if arena.isIncrementDecrement(id), op == .plusAssign || op == .minusAssign,
                   let result = try resolvedIncrementDecrementValue(receiver: left, id: id, expectedResult: field.type) {
                    let converted = try convert(result, to: field.type)
                    instructions.append(property.getter.isStatic ? .putStatic(field, converted) : .putField(field, thisValue!, converted))
                    return arena.incrementDecrementReturnsValue(id) ? converted : nil
                }
                let right = try compoundOperand(rhs, target: field.type)
                if terminated { return nil }
                guard try permitsCompound(left.type, right.type) else { throw fail("Unsupported JVM backing field conversion.", id) }
                let converted = right, result = try value(field.type)
                let operators: [CompoundAssignOp: BinaryOp] = [.plusAssign: .add, .minusAssign: .subtract, .timesAssign: .multiply, .divAssign: .divide, .modAssign: .modulo]
                try compoundInstruction(operators[op]!, left, converted, result)
                instructions.append(property.getter.isStatic ? .putStatic(field, result) : .putField(field, thisValue!, result))
                return arena.incrementDecrementReturnsValue(id) ? result : nil
            }
            if !scopes.contains(where: { $0[name] != nil }), let property = propertyBinding(id) {
                return try propertyCompound(property, receiver: instance(id, property: property), op: op, rhs: rhs, id: id)
            }
            let local = try lookup(name)
            let loaded = try readLocal(local), old = try value(loaded.type)
            // The RHS may reassign this local before the operator call executes.
            instructions.append(.copy(loaded, old))
            if let call = try resolvedCompoundCall(op, receiver: old, rhs: rhs, id: id) {
                if !call.mutatesReceiver, !terminated {
                    guard local.mutable, let result = call.value else { throw fail("Cannot reassign JVM val.", id) }
                    try writeLocal(local, convert(result, to: local.value.type))
                }
                return nil
            }
            if arena.isIncrementDecrement(id), op == .plusAssign || op == .minusAssign,
               let result = try resolvedIncrementDecrementValue(receiver: old, id: id, expectedResult: local.value.type) {
                guard local.mutable else { throw fail("Cannot reassign JVM val.", id) }
                let converted = try convert(result, to: local.value.type)
                try writeLocal(local, converted)
                return arena.incrementDecrementReturnsValue(id) ? converted : nil
            }
            if local.value.type.isText {
                guard local.mutable else { throw fail("JVM compound assignment requires a mutable numeric local.", id) }
                let rawRight = try compoundOperand(rhs, target: old.type)
                if terminated { return nil }
                guard try permitsCompound(old.type, rawRight.type) else { throw fail("JVM compound assignment cannot narrow its numeric result.", id) }
                let right = rawRight
                let result = try value(old.type)
                let binary: BinaryOp
                switch op {
                case .plusAssign: binary = .add
                case .minusAssign: binary = .subtract
                case .timesAssign: binary = .multiply
                case .divAssign: binary = .divide
                case .modAssign: binary = .modulo
                }
                try compoundInstruction(binary, old, right, result); try writeLocal(local, result)
                return arena.incrementDecrementReturnsValue(id) ? result : nil
            }
            guard local.mutable, let carrier = local.value.type.numericCarrier else { throw fail("JVM compound assignment requires a mutable numeric local.", id) }
            let left = try convert(old, to: carrier)
            let rawRight = try compoundOperand(rhs, target: carrier)
            if terminated { return nil }
            guard try permitsCompound(carrier, rawRight.type) else { throw fail("JVM compound assignment cannot narrow its numeric result.", id) }
            let right = try convert(rawRight, to: carrier)
            let result = try value(carrier)
            let binary: BinaryOp
            switch op {
            case .plusAssign: binary = .add
            case .minusAssign: binary = .subtract
            case .timesAssign: binary = .multiply
            case .divAssign: binary = .divide
            case .modAssign: binary = .modulo
            }
            try compoundInstruction(binary, left, right, result)
            let stored = try convert(result, to: local.value.type)
            try writeLocal(local, stored)
            return arena.incrementDecrementReturnsValue(id) ? stored : nil
        case let .binary(op, lhs, rhs, _):
            if op == .add, let folded = try constantFoldedText(id) { return folded }
            return try binary(op, lhs, rhs, id)
        case let .unaryExpr(op, operand, _):
            if let call = try inlineCall([], receiver: operand, id: id)
                ?? textLibraryCall([], receiver: operand, id: id)
                ?? sourceCall([], receiver: operand, id: id) { return call.value }
            if op == .unaryMinus, case let .intLiteral(n, _) = arena.expr(operand), n == 2_147_483_648,
               try program.expressionType(id) == .int { return try constant(.int(.min), .int) }
            let source = try requireValue(operand)
            guard (op == .not && source.type == .boolean) || (op != .not && source.type.isNumeric) else { throw fail("Unsupported JVM unary operand.", id) }
            let type = try program.expressionType(id), operand = try convert(source, to: type)
            let result = try value(type); instructions.append(.unary(op, operand, result)); return result
        case let .call(callee, _, args, _):
            if let symbol = program.sema.bindings.callBinding(for: id)?.chosenCallee,
               isStdlibLazyGetValue(symbol) || isImplicitLazyGetValue(symbol, id: id, argumentCount: args.count) {
                guard let receiver = implicitExtensionReceiver(id) else { throw fail("Missing implicit JVM Lazy receiver.", id) }
                return try lazyGetValueCall(receiver, args: args, id: id)
            }
            if let result = try kotlinAssertCall(args, id: id) { return result.value }
            if let argument = samConstructorArgument(args, id: id) { return try expression(argument) }
            if program.sema.bindings.stdlibSpecialCallKinds[id] == .arrayConstructor {
                return try arrayConstructor(args, id: id)
            }
            if let kind = program.sema.bindings.stdlibSpecialCallKinds[id], kind == .atomicIntArrayFactory || kind == .atomicLongArrayFactory {
                return try atomicArrayConstructor(args, id: id, long: kind == .atomicLongArrayFactory)
            }
            if program.sema.bindings.stdlibSpecialCallKinds[id] == .enumValues,
               let result = try enumValuesCall(args, id: id) {
                return result.value
            }
            if let result = try implicitEnumValues(id, args: args) { return result.value }
            if let value = try nominalCall(id, receiver: nil, name: nil, args: args) { return value.value }
            let invokeReceiver: ExprID?
            if let binding = program.sema.bindings.callBinding(for: id), context.interner.resolve(program.sema.symbols.symbol(binding.chosenCallee)?.name ?? context.interner.intern("")) == "invoke", program.sema.bindings.identifierSymbol(for: callee).flatMap({ program.sema.symbols.symbol($0) })?.kind != .function {
                invokeReceiver = callee
            } else { invokeReceiver = nil }
            if let binding = program.sema.bindings.callBinding(for: id),
               let intrinsic = try stdlibBitIntrinsic(binding.chosenCallee, args: args), intrinsic.takesArgument {
                return try emitFromBits(intrinsic, argument: args[0].expr, receiver: invokeReceiver, id: id)
            }
            if let result = try inlineCall(args, receiver: invokeReceiver, id: id) { return result.value }
            if let result = try textLibraryCall(args, receiver: invokeReceiver, id: id) { return result.value }
            if let result = try sourceCall(args, receiver: invokeReceiver, id: id) { return result.value }
            if invokeReceiver == nil, let result = try implicitTextCall(callee, args: args, id: id) { return result.value }
            if let function = try functionValueCall(callee, args: args, id: id) { return function.value }
            guard args.allSatisfy({ !$0.isSpread }),
                  let binding = program.sema.bindings.callBinding(for: id) else { throw fail("Unsupported JVM call.", id) }
            if let result = try implicitExtensionCall(binding.chosenCallee, args: args, id: id) { return result.value }
            if let result = try implicitCollectionIteratorCall(binding.chosenCallee, args: args, id: id) { return result.value }
            if let result = try intrinsicCall(binding.chosenCallee, args: args, id: id) { return result.value }
            if let method = program.methods[binding.chosenCallee] ?? context.jvmImports?.method(for: binding.chosenCallee) {
                return try foreign(method, receiver: method.isConstructor || method.isStatic ? nil : instance(id), args: args, id: id)
            }
            if let function = program.references[binding.chosenCallee] {
                guard args.count == function.parameters.count else { throw fail("JVM argument count mismatch.", id) }
                var values: [JVMValue] = []
                for (arg, type) in zip(args, function.parameters) { values.append(try convert(requireValue(arg.expr), to: type)) }
                let result = function.result == .unit ? nil : try value(function.result)
                instructions.append(.call(function, values, result)); return try result.map { try convert($0, to: program.expressionType(id)) }
            }
            guard let symbol = program.sema.symbols.symbol(binding.chosenCallee),
                  let site = symbol.declSite,
                  context.sourceManager.path(of: site.start.file) == JVMPreparationPhase.consolePath else { throw fail("JVM M6 can call only source functions and print/println.", id) }
            let name = context.interner.resolve(symbol.name)
            guard ["print", "println"].contains(name), args.count <= 1 else { throw fail("Unsupported JVM console call.", id) }
            let argument = try args.first.map { arg in
                let raw = try requireValue(arg.expr)
                // The blank-classpath JVM route uses the physical long carrier
                // for non-null Duration, but Kotlin's console API prints the
                // logical value. Reuse the existing value-class boxing route;
                // ordinary Long and already boxed nullable values are unchanged.
                if program.usesLegacyDurationLongMapping(), raw.type == .long,
                   let semantic = program.sema.bindings.exprType(for: arg.expr),
                   case let .classType(duration) = program.sema.types.kind(of: program.specialized(semantic)),
                   program.sema.symbols.symbol(duration.classSymbol)?.fqName
                       == KnownCompilerNames(interner: context.interner).kotlinTimeDurationFQName {
                    return try convert(raw, to: .reference("kotlin/time/Duration", nullable: false))
                }
                return raw
            }
            instructions.append(.print(argument, newline: name == "println")); return nil
        case let .memberAssign(receiver, _, rhs, _):
            guard let property = propertyBinding(id) else { throw fail("Missing JVM property assignment binding.", id) }
            let object = try property.getter.isStatic && property.getter.parameters.isEmpty
                ? constant(.null, .reference("java/lang/Object", nullable: true))
                : requireValue(receiver)
            let result = try requireValue(rhs)
            try writeProperty(property, receiver: object, value: result, at: id, initializing: reference.name == "<init>" || initializingObject, special: isSuper(receiver), superReceiver: receiver)
            return nil
        case let .safeMemberAssign(receiver, _, rhs, _):
            guard let property = propertyBinding(id) else {
                throw fail("Missing JVM safe property assignment binding.", id)
            }
            let source = try requireValue(receiver)
            let end = label()
            if source.type.referenceName != nil {
                let present = try value(.boolean)
                instructions.append(.referenceCompare(.notEqual, source, try constant(.null, source.type), present))
                instructions.append(.jumpIfFalse(present, end))
            }
            if let result = try expression(rhs), !terminated {
                try writeProperty(property, receiver: source, value: result, at: id)
            }
            mark(end)
            return nil
        case let .memberCompoundAssign(op, receiver, _, rhs, _):
            guard let property = propertyBinding(id) else { throw fail("Missing JVM property assignment binding.", id) }
            let object = try property.getter.isStatic && property.getter.parameters.isEmpty
                ? constant(.null, .reference("java/lang/Object", nullable: true))
                : requireValue(receiver)
            return try propertyCompound(property, receiver: object, op: op, rhs: rhs, id: id, special: isSuper(receiver), superReceiver: receiver)
        case let .memberCall(receiver, name, typeArgs, args, _):
            if program.sema.bindings.isFQNTopLevelCallExpr(id),
               let result = try kotlinAssertCall(args, id: id) {
                return result.value
            }
            if let composer = try readCurrentComposer(id) { return composer }
            if let folded = try constantFoldedText(id) { return folded }
            return try memberExpression(id, receiver: receiver, name: name, typeArgs: typeArgs, args: args)
        case let .safeMemberCall(receiver, name, typeArgs, args, _):
            return try safeMemberExpression(id, receiver: receiver, name: name, typeArgs: typeArgs, args: args, discarded: discarded)
        case .lambdaLiteral: return try closure(id)
        case let .callableRef(receiver, member, _): return try reflectionReference(id, receiver: receiver, member: member)
        case let .asCast(source, _, safe, _):
            return try checkedCast(source, safe: safe, id: id)
        case let .isCheck(source, _, negated, _):
            return try instanceCheck(source, negated: negated, id: id)
        case let .indexedAccess(receiver, indices, _): return try indexedGet(receiver, indices, id)
        case let .indexedAssign(receiver, indices, source, _): try indexedSet(receiver, indices, source, id); return nil
        case let .indexedCompoundAssign(op, receiver, indices, source, _): return try indexedCompound(op, receiver, indices, source, id)
        case let .tryExpr(body, catches, finalizer, _): return try tryExpression(id, body, catches, finalizer, discarded: discarded)
        case let .throwExpr(source, _):
            let thrown = try requireValue(source)
            instructions.append(.throwValue(thrown)); terminated = true; return nil
        case let .blockExpr(statements, trailing, _):
            scopes.append([:]); defer { scopes.removeLast() }
            var result: JVMValue?
            for statement in statements where !terminated { _ = try expression(statement, discarded: true) }
            if let trailing, !terminated { result = try expression(trailing, discarded: discarded) }
            return result
        case let .ifExpr(condition, thenExpr, elseExpr, _): return try conditional(id, condition, thenExpr, elseExpr, discarded: discarded)
        case let .whileExpr(condition, body, label, _):
            let test = self.label(), exit = self.label()
            mark(test); let check = try requireValue(condition)
            guard check.type == .boolean else { throw fail("JVM while condition must be Boolean.", id) }
            instructions.append(.jumpIfFalse(check, exit)); loops.append(LoopFrame(label: label, exit: exit, next: test, allocationDepth: pendingAllocations.count))
            _ = try expression(body, discarded: true); loops.removeLast()
            if !terminated { jump(test) }; mark(exit); return nil
        case let .doWhileExpr(body, condition, label, _):
            let start = self.label(), test = self.label(), exit = self.label()
            scopes.append([:]); defer { scopes.removeLast() }
            mark(start); loops.append(LoopFrame(label: label, exit: exit, next: test, allocationDepth: pendingAllocations.count))
            if case let .blockExpr(statements, trailing, _) = arena.expr(body) {
                for statement in statements where !terminated { _ = try expression(statement, discarded: true) }
                if let trailing, !terminated { _ = try expression(trailing, discarded: true) }
            } else { _ = try expression(body, discarded: true) }
            if terminated, !instructions.contains(where: { if case let .jump(target) = $0 { return target == test }; return false }) {
                loops.removeLast()
                if instructions.contains(where: { if case let .jump(target) = $0 { return target == exit }; return false }) { mark(exit) }
                return nil
            }
            mark(test); let check = try expression(condition)
            loops.removeLast()
            if !terminated {
                guard let check, check.type == .boolean else { throw fail("JVM do-while condition must be Boolean.", id) }
                instructions.append(.jumpIfFalse(check, exit)); jump(start); mark(exit)
            } else if instructions.contains(where: { if case let .jump(target) = $0 { return target == exit }; return false }) {
                mark(exit)
            }
            return nil
        case let .forExpr(name, iterable, body, label, _):
            guard let name else { throw fail("Unsupported JVM for loop.", id) }
            try forLoop(name, iterable, body, id, label: label); return nil
        case let .forDestructuringExpr(names, iterable, body, _, _):
            try forLoop(nil, iterable, body, id, destructuringNames: names, label: arena.loopLabel(for: id)); return nil
        case let .breakExpr(label, _), let .continueExpr(label, _):
            let targetIndex: Int?
            if let label {
                targetIndex = loops.lastIndex { $0.label == label }
            } else {
                targetIndex = loops.indices.last
            }
            guard let targetIndex else { throw fail("JVM break/continue requires a matching enclosing loop.", id) }
            let loop = loops[targetIndex]
            instructions.append(.abandonAllocations(Array(pendingAllocations.dropFirst(loop.allocationDepth))))
            try emitFinalizers(leavingLoop: targetIndex + 1)
            if terminated { return nil }
            if case .breakExpr = expr { jump(loop.exit) } else { jump(loop.next) }; return nil
        case let .returnExpr(returned, label, _):
            if try inlineReturn(id, returned: returned) { return nil }
            if let lambdaID {
                guard program.sema.bindings.lambdaReturnTargets[id] == lambdaID else { throw fail("JVM M6 supports returns local to the current lambda.", id) }
            } else if label != nil { throw fail("JVM return labels require a lambda.", id) }
            if reference.result == .unit {
                if let returned { _ = try expression(returned) }
                if !terminated { try emitFinalizers(); if !terminated { instructions.append(.returnValue(nil)) } }
            } else if returned == nil {
                // A bare `return`/`return@label` means the Kotlin return type is
                // Unit, but the physical result may still be a reference: closure
                // helpers box it as kotlin.Unit, and suspend state machines take
                // java/lang.Object (rewritten to Unit.INSTANCE by coroutine
                // lowering, which keys off the nil-return marker).
                if isSuspendBody || declaration.isSuspend {
                    try emitFinalizers()
                    if !terminated { instructions.append(.returnValue(nil)) }
                } else {
                    let unit = try value(.reference("kotlin/Unit", nullable: false))
                    instructions.append(.getStatic(JVMField(owner: "kotlin/Unit", name: "INSTANCE", type: unit.type, access: 0x19), unit))
                    let result = try convert(unit, to: reference.result)
                    try emitFinalizers()
                    if !terminated { instructions.append(.returnValue(result)) }
                }
            } else {
                guard let returned else { throw fail("JVM function must return a value.", id) }
                let result = try convert(requireValue(returned), to: reference.result)
                try emitFinalizers()
                if !terminated { instructions.append(.returnValue(result)) }
            }
            terminated = true; return nil
        }
    }

    func widenedIntegerConstantExpression(_ id: ExprID, expr: Expr) throws -> JVMValue? {
        switch expr {
        case .binary, .memberCall, .unaryExpr:
            break
        default:
            return nil
        }
        guard let value = program.sema.bindings.constExprValue(for: id) else { return nil }
        let type = try program.expressionType(id)
        switch value {
        case let .intLiteral(number):
            guard [.int, .byte, .short].contains(type), let number = Int32(exactly: number) else { return nil }
            return try constant(.int(number), type)
        case let .longLiteral(number) where type == .long:
            return try constant(.long(number), .long)
        default:
            return nil
        }
    }
}

extension JVMFunctionBuilder {
    func foreign(_ method: JVMForeignMethod, receiver: JVMValue?, args: [CallArgument], id: ExprID) throws -> JVMValue? {
        if method.isConstructor, program.classes.values.contains(where: { $0.name == method.owner && $0.isEnum }) {
            throw fail("JVM enum constructors can only initialize enum entries.", id)
        }
        guard args.count == method.parameters.count, !(method.isConstructor && (context.jvmImports?.classes[method.owner]?.flags ?? 0) & 0x0400 != 0) else { throw fail("Unsupported JVM constructor or argument count.", id) }
        var object = receiver
        if let receiver, receiver.type.referenceName == nil { object = try convert(receiver, to: .reference("java/lang/Object", nullable: false)) }
        if method.isConstructor {
            object = try value(method.result)
            // NEW triggers the owner's <clinit> (companion initialization);
            // kotlinc runs it before evaluating constructor arguments. Force it
            // eagerly here and keep the allocation itself after the arguments.
            instructions.append(.initializeClass(method.owner))
        }
        var values: [JVMValue] = []
        for (index, pair) in zip(args, method.parameters).enumerated() {
            let (arg, type) = pair
            var source = try requireValue(arg.expr)
            if source.type.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true,
               let binding = program.sema.bindings.callBinding(for: id),
               let signature = program.sema.symbols.functionSignature(for: binding.chosenCallee),
               signature.parameterTypes.indices.contains(index),
               case let .classType(target) = program.sema.types.kind(of: signature.parameterTypes[index]),
               program.sema.symbols.symbol(target.classSymbol)?.flags.contains(.funInterface) == true,
               TypeCheckHelpers().effectiveSamAbstractMethod(for: target.classSymbol, symbols: program.sema.symbols, types: program.sema.types) != nil {
                source = try adaptSAM(source, target: signature.parameterTypes[index], at: arg.expr)
            }
            values.append(try convert(source, to: type))
        }
        let resultType = method.isConstructor ? method.result : try program.expressionType(id)
        let result = method.isConstructor || method.result == .unit || resultType == .unit ? nil : try value(resultType)
        if method.isConstructor, let object { instructions.append(.allocate(method.owner, object)) }
        instructions.append(.foreignCall(method, receiver: object, arguments: values, result: result))
        return method.isConstructor ? object : result
    }
}
