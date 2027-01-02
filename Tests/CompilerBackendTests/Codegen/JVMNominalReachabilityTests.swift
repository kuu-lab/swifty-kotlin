#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing

@Suite
struct JVMNominalReachabilityTests {
    private func frontend(_ source: String) -> FrontendResult {
        let path = "/virtual/NominalReachability.kt"
        let options = CompilerOptions(
            moduleName: "NominalReachability",
            inputs: [path],
            outputPath: "/virtual/classes",
            emit: .jvmClass,
            target: .hostDefault(),
            includeStdlib: false
        )
        return CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
    }

    @Test
    func catalogNominalSelectionUsesFileOwnershipAndResolvedNamesAfterRename() throws {
        let fixtures: [(source: String, fqName: [String])] = [
            ("package kotlin.coroutines\ninternal class SafeContinuation<in T> {}", ["kotlin", "coroutines", "SafeContinuation"]),
            ("package kotlin.time\nclass Instant {}", ["kotlin", "time", "Instant"]),
            ("package kotlin.random\nabstract class Random {}", ["kotlin", "random", "Random"]),
            ("package kotlin\nclass Result<out T> {}", ["kotlin", "Result"]),
            ("package kotlin.collections\ninterface Grouping<T, out K> {}", ["kotlin", "collections", "Grouping"]),
            ("package kotlin.text\nobject Charsets {}", ["kotlin", "text", "Charsets"]),
            ("package java.util\nclass AbstractList<T> {}", ["java", "util", "AbstractList"]),
            ("package java.util\nclass AbstractSet<T> {}", ["java", "util", "AbstractSet"]),
            ("package java.util\nclass AbstractMap<K, V> {}", ["java", "util", "AbstractMap"]),
            ("package java.util\nclass AbstractCollection<T> {}", ["java", "util", "AbstractCollection"]),
            ("package kotlin.collections\nclass IndexedValue<out T> {}", ["kotlin", "collections", "IndexedValue"]),
            ("package kotlin.coroutines\nclass AbstractCoroutineContextElement {}", ["kotlin", "coroutines", "AbstractCoroutineContextElement"]),
            ("package kotlin.coroutines\nclass AbstractCoroutineContextKey<B, E> {}", ["kotlin", "coroutines", "AbstractCoroutineContextKey"]),
            ("package java.util\ninterface ListIterator<T> {}", ["java", "util", "ListIterator"]),
            ("package java.util\ninterface RandomAccess {}", ["java", "util", "RandomAccess"]),
            ("package java.util\ninterface MapEntry<K, V> {}", ["java", "util", "MapEntry"]),
            ("package kotlin.coroutines\ninterface CoroutineContext {}", ["kotlin", "coroutines", "CoroutineContext"]),
            ("package kotlin.coroutines\ninterface ContinuationInterceptor {}", ["kotlin", "coroutines", "ContinuationInterceptor"]),
            ("package kotlin.coroutines\nobject EmptyCoroutineContext {}", ["kotlin", "coroutines", "EmptyCoroutineContext"]),
            ("package kotlin\ninterface Lazy<out T> {}", ["kotlin", "Lazy"]),
            ("package kotlin\nenum class LazyThreadSafetyMode { SYNCHRONIZED }", ["kotlin", "LazyThreadSafetyMode"]),
        ]
        let sources = SourceManager()
        let paths = fixtures.indices.map { "RenamedCatalog\($0).kt" }
        let files = zip(paths, fixtures).map { entry in
            sources.addFile(path: entry.0, contents: Data(entry.1.source.utf8), origin: .residualStdlib)
        }
        let lookalikePath = "UserLookalikes.kt"
        let lookalike = sources.addFile(path: lookalikePath, contents: Data("""
            package lookalike
            class Result {}
            class SafeContinuation {}
            """.utf8), origin: .user)
        let options = CompilerOptions(
            moduleName: "CatalogProvenance", inputs: paths + [lookalikePath],
            outputPath: "/virtual/classes", emit: .jvmClass,
            target: .hostDefault(), includeStdlib: false
        )
        let context = CompilationContext(options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner())
        context.jvmStdlibDeclarationFiles.formUnion(files)
        try LexPhase().run(context)
        try ParsePhase().run(context)
        try BuildASTPhase().run(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let builder = try JVMProgramBuilder(context: context)
        let names = fixtures.map { $0.fqName }
        for (index, fileID) in files.enumerated() {
            let file = try #require(ast.files.first { $0.fileID == fileID })
            try #require(file.topLevelDecls.count == 1)
            let id = file.topLevelDecls[0]
            let name = fixtures[index].fqName
            #expect(builder.catalogNominalMatches(id, fileID: fileID, names: [name]))
            #expect(!builder.catalogNominalMatches(id, fileID: fileID, names: [["lookalike", name.last!]]))
            // Even an exact resolved symbol from a residual-source origin is
            // not catalog-owned once its FileID is absent from the registration.
            context.jvmStdlibDeclarationFiles.remove(fileID)
            #expect(!builder.catalogNominalMatches(id, fileID: fileID, names: [name]))
            context.jvmStdlibDeclarationFiles.insert(fileID)
        }
        let userFile = try #require(ast.files.first { $0.fileID == lookalike })
        for id in userFile.topLevelDecls {
            #expect(!builder.catalogNominalMatches(id, fileID: lookalike, names: names))
        }
    }

    @Test
    func catalogCompanionRequiresExactResolvedFieldAndAbsentPhysicalOwner() throws {
        let entries = try JVMStdlibCatalog.manifest().declarations
        let sources = SourceManager()
        let file = sources.addFile(path: "RenamedInstant.kt", contents: Data("""
            package kotlin.time
            class Instant { companion object { fun make(): Int = 1 } }
            class Other { companion object { fun make(): Int = 2 } }
            """.utf8), origin: .residualStdlib)
        let user = sources.addFile(path: "<kswiftk-jvm>/instant.kt", contents: Data("""
            package lookalike
            class Instant { companion object { fun make(): Int = 3 } }
            """.utf8), origin: .user)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "CatalogCompanionField", inputs: [sources.path(of: file), sources.path(of: user)],
                outputPath: "/virtual/classes", emit: .jvmClass, target: .hostDefault(), includeStdlib: false),
            sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        let entry = try #require(entries.first { $0.path == "declarations/Instant.kt" })
        let binding = try #require(entry.textLibraryBinding)
        let contract = try #require(binding.companionSingletonField)
        context.jvmStdlibDeclarationFiles.insert(file)
        context.jvmTextLibraryBindings[file] = binding
        try LexPhase().run(context)
        try ParsePhase().run(context)
        try BuildASTPhase().run(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let builder = try JVMProgramBuilder(context: context)
        let instant = try #require(sema.symbols.lookup(fqName: ["kotlin", "time", "Instant"].map(context.interner.intern)))
        let other = try #require(sema.symbols.lookup(fqName: ["kotlin", "time", "Other"].map(context.interner.intern)))
        let lookalike = try #require(sema.symbols.lookup(fqName: ["lookalike", "Instant"].map(context.interner.intern)))
        let field = try #require(try builder.catalogCompanionField(for: instant))
        #expect(field.owner == "kotlin/time/Instant")
        #expect(field.name == "Companion")
        #expect(field.type.descriptor == "Lkotlin/time/Instant$Companion;")
        #expect(field.access == 0x19)
        #expect(try builder.catalogCompanionField(for: other) == nil)
        #expect(try builder.catalogCompanionField(for: lookalike) == nil)

        func bind(_ field: JVMTextLibrarySourceBinding.CompanionSingletonField?) {
            context.jvmTextLibraryBindings[file] = JVMTextLibrarySourceBinding(
                companionSingletonField: field, runtimeFacade: binding.runtimeFacade,
                legacyFunctionFacade: binding.legacyFunctionFacade,
                legacyFunctionFacadeOverrides: binding.legacyFunctionFacadeOverrides,
                legacyTextLibraryBinding: binding.legacyTextLibraryBinding,
                inlineBodyOnly: binding.inlineBodyOnly,
                publicInlineFacadeReferences: binding.publicInlineFacadeReferences
            )
        }
        for invalid in [
            JVMTextLibrarySourceBinding.CompanionSingletonField(owner: "wrong/Instant", name: contract.name, companion: contract.companion),
            .init(owner: contract.owner, name: "Wrong", companion: contract.companion),
            .init(owner: contract.owner, name: contract.name, companion: "wrong/Companion"),
        ] {
            bind(invalid)
            #expect(try builder.catalogCompanionField(for: instant) == nil)
        }
        bind(nil)
        #expect(try builder.catalogCompanionField(for: instant) == nil)
        bind(contract)
        context.jvmStdlibDeclarationFiles.remove(file)
        #expect(try builder.catalogCompanionField(for: instant) == nil)
        context.jvmStdlibDeclarationFiles.insert(file)

        // The presence of a physical class is authoritative even if its
        // companion field is absent or mismatched.
        let imports = JVMClasspathIndex()
        context.jvmImports = imports
        var physical = JVMClassInfo(name: contract.owner, flags: 1, superclass: "java/lang/Object", interfaces: [], methods: [])
        imports.classes[contract.owner] = physical
        #expect(try builder.catalogCompanionField(for: instant) == nil)
        physical.fields = [JVMForeignField(name: contract.name, descriptor: "Ljava/lang/Object;", access: 0x19)]
        imports.classes[contract.owner] = physical
        #expect(try builder.catalogCompanionField(for: instant) == nil)
    }

    @Test
    func functionScopedInvisibleSuppressionBindsCatalogMember() throws {
        let sources = SourceManager()
        let declaration = sources.addFile(
            path: "CatalogSafeContinuation.kt",
            contents: Data("""
                package kotlin.coroutines
                internal class SafeContinuation<in T> {
                    internal fun getOrThrow(): Any? = null
                }
                """.utf8), origin: .residualStdlib
        )
        let user = sources.addFile(path: "User.kt", contents: Data("""
            import kotlin.coroutines.*

            @Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
            fun probe(safe: SafeContinuation<Int>): Any? = safe.getOrThrow()
            """.utf8), origin: .user)
        let options = CompilerOptions(
            moduleName: "ScopedInvisibleMember", inputs: [sources.path(of: declaration), sources.path(of: user)],
            outputPath: "/virtual/classes", emit: .jvmClass,
            target: .hostDefault(), includeStdlib: false
        )
        let context = CompilationContext(options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner())
        context.jvmStdlibDeclarationFiles.insert(declaration)
        try LexPhase().run(context)
        try ParsePhase().run(context)
        try BuildASTPhase().run(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let member = try #require(sema.symbols.lookup(fqName:
            ["kotlin", "coroutines", "SafeContinuation", "getOrThrow"].map(context.interner.intern)))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == member })
        let builder = try JVMProgramBuilder(context: context)
        try builder.prepareTextLibrary()
        let method = try #require(builder.textLibraryMethods[member]?.method)
        #expect(method.owner == "kotlin/coroutines/SafeContinuation")
        #expect(method.name == "getOrThrow")
        #expect(method.descriptor == "()Ljava/lang/Object;")
        #expect(!method.isStatic)
    }

    @Test
    func renamedDurationAndRangeDeclarationsKeepTheirJvmBindings() throws {
        let sources = SourceManager()
        let duration = sources.addFile(
            path: "RenamedDuration.kt",
            contents: Data("package kotlin.time\nclass Duration { fun isNegative(): Boolean = false }".utf8),
            origin: .residualStdlib
        )
        let ranges = sources.addFile(
            path: "RenamedRanges.kt",
            contents: Data("package kotlin.ranges\ninterface ClosedRange { val start: Int }\ninterface OpenEndRange { val endExclusive: Int }".utf8),
            origin: .residualStdlib
        )
        let lookalike = sources.addFile(
            path: "<kswiftk-jvm>/duration.kt",
            contents: Data("package lookalike\nclass Duration { fun isNegative(): Boolean = false }".utf8),
            origin: .user
        )
        let options = CompilerOptions(
            moduleName: "RenamedCatalogBindings",
            inputs: [sources.path(of: duration), sources.path(of: ranges), sources.path(of: lookalike)],
            outputPath: "/virtual/classes", emit: .jvmClass,
            target: .hostDefault(), includeStdlib: false
        )
        let context = CompilationContext(options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner())
        context.jvmStdlibDeclarationFiles.formUnion([duration, ranges])
        try LexPhase().run(context)
        try ParsePhase().run(context)
        try BuildASTPhase().run(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let builder = try JVMProgramBuilder(context: context)
        try builder.prepareTextLibrary()

        for (fileID, expectedOwner) in [(duration, "kotlin/time/Duration"), (lookalike, "lookalike/Duration")] {
            let file = try #require(ast.files.first { $0.fileID == fileID })
            guard case let .classDecl(declaration) = ast.arena.decl(try #require(file.topLevelDecls.first)) else {
                Issue.record("Expected a Duration class")
                continue
            }
            let member = try #require(declaration.memberFunctions.first)
            let symbol = try #require(sema.bindings.declSymbol(for: member))
            if fileID == duration {
                let method = try #require(builder.textLibraryMethods[symbol]?.method)
                #expect(method.owner == expectedOwner)
                #expect(method.name == "isNegative-impl")
                #expect(method.descriptor == "(J)Z")
                #expect(method.isStatic)
            } else {
                #expect(builder.textLibraryMethods[symbol] == nil)
            }
        }

        let rangeFile = try #require(ast.files.first { $0.fileID == ranges })
        let rangeExpectations = [("ClosedRange", "getStart"), ("OpenEndRange", "getEndExclusive")]
        try #require(rangeFile.topLevelDecls.count == rangeExpectations.count)
        for (id, expected) in zip(rangeFile.topLevelDecls, rangeExpectations) {
            guard case let .interfaceDecl(declaration) = ast.arena.decl(id) else {
                Issue.record("Expected a range interface")
                continue
            }
            let property = try #require(declaration.memberProperties.first)
            let symbol = try #require(sema.bindings.declSymbol(for: property))
            let method = try #require(builder.textLibraryProperties[symbol])
            let name = context.interner.resolve(declaration.name)
            #expect(name == expected.0)
            #expect(method.owner == "kotlin/ranges/" + expected.0)
            #expect(method.name == expected.1)
            #expect(method.isInterface)
        }
    }

    @Test
    func renamedCatalogFilesRetainExplicitFacadeAndInlineBindings() throws {
        let sources = SourceManager()
        let entries = try JVMStdlibCatalog.manifest().declarations
        let fixtures: [(resource: String?, path: String, source: String, name: String, owner: String?, adaptation: String?, inline: Bool)] = [
            ("declarations/SequenceFunctions.kt", "RenamedSequence.kt", "package kotlin.sequences\nfun Int.toMap(): Int = 0", "toMap", "kotlin/collections/MapsKt", nil, false),
            ("declarations/Regex.kt", "RenamedRegexGet.kt", "package kotlin.text\nfun Int.get(): Int = 0", "get", "kotlin/text/jdk8/RegexExtensionsJDK8Kt", nil, false),
            ("declarations/Regex.kt", "RenamedRegexFactory.kt", "package kotlin.text\nfun Int.toRegex(): Int = 0", "toRegex", "kotlin/text/StringsKt", "toRegex", false),
            ("declarations/Regex.kt", "RenamedRegexExtension.kt", "package kotlin.text\nfun Int.matches(): Int = 0", "matches", "kotlin/text/StringsKt", "regexExtension", false),
            ("declarations/PairFunctions.kt", "RenamedInline.kt", "package kotlin\ninline fun fixtureInline(): Int = 0", "fixtureInline", nil, nil, true),
            ("declarations/ArrayUtilities.kt.tmpl", "RenamedFacade.kt", "package kotlin.collections\nfun Int.facadeProbe(): Int = 0", "facadeProbe", "kotlin/collections/ArraysKt", nil, false),
            (nil, "<kswiftk-jvm>/m20-sequence-runtime.kt", "package lookalike\nfun Int.toMap(): Int = 0", "toMap", nil, nil, false),
        ]
        let files = fixtures.map { fixture in
            sources.addFile(path: fixture.path, contents: Data(fixture.source.utf8),
                            origin: fixture.resource == nil ? .user : .residualStdlib)
        }
        let options = CompilerOptions(
            moduleName: "RenamedFacadeBindings", inputs: fixtures.map { $0.path },
            outputPath: "/virtual/classes", emit: .jvmClass,
            target: .hostDefault(), includeStdlib: false
        )
        let context = CompilationContext(options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner())
        for (file, fixture) in zip(files, fixtures) {
            if let resource = fixture.resource {
                let declaration = try #require(entries.first { $0.path == resource })
                let binding = try #require(declaration.textLibraryBinding)
                context.jvmStdlibDeclarationFiles.insert(file)
                context.jvmTextLibraryBindings[file] = binding
            }
        }
        try LexPhase().run(context)
        try ParsePhase().run(context)
        try BuildASTPhase().run(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let builder = try JVMProgramBuilder(context: context)
        try builder.prepareTextLibrary()
        for (fileID, fixture) in zip(files, fixtures) {
            let file = try #require(ast.files.first { $0.fileID == fileID })
            let id = try #require(file.topLevelDecls.first)
            let symbol = try #require(sema.bindings.declSymbol(for: id))
            #expect(sema.symbols.symbol(symbol)?.name == context.interner.intern(fixture.name))
            if let owner = fixture.owner {
                let entry = try #require(builder.textLibraryMethods[symbol])
                #expect(entry.method.owner == owner)
                #expect(entry.method.name == fixture.name)
                #expect(entry.method.descriptor == "(I)I")
                #expect(entry.method.isStatic)
                #expect(entry.adaptation == fixture.adaptation)
            } else {
                #expect(builder.textLibraryMethods[symbol] == nil)
            }
            #expect((builder.inlineDeclarations[symbol] != nil) == fixture.inline)
        }
    }

    @Test(arguments: [false, true])
    func facadeCatalogNominalMembersUseFileBindingNotNominalNamesOrPaths(renamed: Bool) throws {
        let fixtures = [
            (resource: "declarations/Instant.kt", facade: "kotlin/time/InstantKt",
             source: "package kotlin.time\nclass Instant { fun toEpochMilliseconds(): Long = 0L }",
             nominal: ["kotlin", "time", "Instant"], member: "toEpochMilliseconds", descriptor: "()J", isInterface: false),
            (resource: "declarations/Random.kt", facade: "kotlin/random/RandomKt",
             source: "package kotlin.random\nabstract class Random { abstract fun nextBits(bitCount: Int): Int }\nfun Random(seed: Int): Random = null!!",
             nominal: ["kotlin", "random", "Random"], member: "nextBits", descriptor: "(I)I", isInterface: false),
            (resource: "declarations/Grouping.kt", facade: "kotlin/collections/CollectionsKt",
             source: "package kotlin.collections\ninterface Grouping<T, out K> { fun keyOf(element: T): K }",
             nominal: ["kotlin", "collections", "Grouping"], member: "keyOf", descriptor: "(Ljava/lang/Object;)Ljava/lang/Object;", isInterface: true),
        ]
        // Decode the actual manifest with only these three virtual paths
        // changed, then inspect the original authored declaration inventory.
        let manifestURL = try JVMStdlibCatalog.resourceRoot().appendingPathComponent("jvm/manifest.json")
        var manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        var rows = try #require(manifest["declarations"] as? [[String: Any]])
        if renamed {
            for (index, fixture) in fixtures.enumerated() {
                let row = try #require(rows.firstIndex { $0["path"] as? String == fixture.resource })
                rows[row]["virtualPath"] = "RenamedNominal\(index).kt"
            }
        }
        manifest["declarations"] = rows
        let entries = try JVMStdlibCatalog.decodeManifest(JSONSerialization.data(withJSONObject: manifest)).declarations
        let selected = try fixtures.map { fixture in try #require(entries.first { $0.path == fixture.resource }) }
        let inventoryContext = CompilationContext(
            options: CompilerOptions(moduleName: "CatalogNominalInventory", inputs: [],
                outputPath: "/virtual/classes", emit: .jvmClass, target: .hostDefault(), includeStdlib: false),
            sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try JVMStdlibCatalog.injectDeclarations(into: inventoryContext, selected: selected)
        try LexPhase().run(inventoryContext)
        try ParsePhase().run(inventoryContext)
        try BuildASTPhase().run(inventoryContext)
        try #require(!inventoryContext.diagnostics.hasError, "\(inventoryContext.diagnostics.diagnostics)")
        let inventory = try #require(inventoryContext.ast)
        for (entry, fixture) in zip(selected, fixtures) {
            let file = try #require(inventory.files.first {
                inventoryContext.sourceManager.path(of: $0.fileID) == entry.virtualPath
            })
            let nominals = file.topLevelDecls.compactMap { id -> InternedString? in
                switch inventory.arena.decl(id) {
                case let .classDecl(declaration): return declaration.name
                case let .interfaceDecl(declaration): return declaration.name
                case let .objectDecl(declaration): return declaration.name
                default: return nil
                }
            }
            #expect(nominals.map(inventoryContext.interner.resolve) == [fixture.nominal.last!])
            #expect(inventoryContext.jvmTextLibraryBindings[file.fileID]?.legacyTextLibraryBinding == .nominalMembers)
        }

        let sources = SourceManager()
        var catalogFiles: [FileID] = []
        var bindings: [JVMTextLibrarySourceBinding] = []
        var paths: [String] = []
        for fixture in fixtures {
            let entry = try #require(entries.first { $0.path == fixture.resource })
            let binding = try #require(entry.textLibraryBinding)
            #expect(binding.legacyTextLibraryBinding == .nominalMembers)
            #expect(binding.runtimeFacade == fixture.facade)
            let path = entry.virtualPath
            paths.append(path)
            catalogFiles.append(sources.addFile(path: path, contents: Data(fixture.source.utf8), origin: .residualStdlib))
            bindings.append(binding)
        }
        let lookalikePath = renamed ? "<kswiftk-jvm>/grouping.kt" : "UserGrouping.kt"
        let lookalike = sources.addFile(path: lookalikePath, contents: Data("""
            package lookalike
            class Instant { fun toEpochMilliseconds(): Long = 1L }
            class Random { fun nextBits(bitCount: Int): Int = bitCount }
            interface Grouping<T, out K> { fun keyOf(element: T): K }
            """.utf8), origin: .user)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "CatalogNominalMembers", inputs: paths + [lookalikePath],
                outputPath: "/virtual/classes", emit: .jvmClass, target: .hostDefault(), includeStdlib: false),
            sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        for (file, binding) in zip(catalogFiles, bindings) {
            context.jvmStdlibDeclarationFiles.insert(file)
            context.jvmTextLibraryBindings[file] = binding
        }
        try LexPhase().run(context)
        try ParsePhase().run(context)
        try BuildASTPhase().run(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let builder = try JVMProgramBuilder(context: context)
        try builder.prepareTextLibrary()
        for fixture in fixtures {
            let member = try #require(sema.symbols.lookup(fqName: (fixture.nominal + [fixture.member]).map(context.interner.intern)))
            let method = try #require(builder.textLibraryMethods[member]?.method)
            #expect(method.owner == fixture.nominal.joined(separator: "/"))
            #expect(method.name == fixture.member)
            #expect(method.descriptor == fixture.descriptor)
            #expect(method.isInterface == fixture.isInterface)
            #expect(!method.isStatic)
            let user = try #require(sema.symbols.lookup(fqName: ["lookalike", fixture.nominal.last!, fixture.member].map(context.interner.intern)))
            #expect(builder.textLibraryMethods[user] == nil)
            #expect(sema.symbols.symbol(user)?.declSite?.start.file == lookalike)
        }
        let factory = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "random", "Random"].map(context.interner.intern)).first {
            sema.symbols.functionSignature(for: $0) != nil
        })
        let factoryMethod = try #require(builder.textLibraryMethods[factory]?.method)
        #expect(factoryMethod.owner == "kotlin/random/RandomKt")
        #expect(factoryMethod.name == "Random")
        #expect(factoryMethod.descriptor == "(I)Lkotlin/random/Random;")
        #expect(factoryMethod.isStatic)
    }

    @Test
    func lazyCatalogRegistersFacadeFunctionsButNotGetValue() throws {
        let result = frontend("fun answer(): Int = 42")
        let ast = try #require(result.context.ast)
        let sema = try #require(result.context.sema)
        let builder = try JVMProgramBuilder(context: result.context)
        try builder.prepareTextLibrary()
        let file = try #require(ast.files.first { file in
            file.topLevelDecls.contains { id in
                guard case .interfaceDecl = ast.arena.decl(id) else { return false }
                return builder.catalogNominalMatches(id, fileID: file.fileID, names: [["kotlin", "Lazy"]])
            }
        })
        let functions: [(String, SymbolID)] = file.topLevelDecls.compactMap { id in
            guard case let .funDecl(function) = ast.arena.decl(id),
                  let symbol = sema.bindings.declSymbol(for: id)
            else { return nil }
            return (result.context.interner.resolve(function.name), symbol)
        }
        #expect(functions.map { $0.0 }.sorted() == ["getValue", "lazy", "lazy", "lazy", "lazyOf"])
        for (name, symbol) in functions {
            if name == "getValue" {
                #expect(builder.textLibraryMethods[symbol] == nil)
            } else {
                #expect(builder.textLibraryMethods[symbol]?.method.owner == "kotlin/LazyKt")
            }
        }
    }

    @Test
    func stringConstructorsStayDistinctFromInlineUtf8FacadeFunctions() throws {
        let result = frontend("fun answer(): Int = 42")
        let ast = try #require(result.context.ast)
        let sema = try #require(result.context.sema)
        let builder = try JVMProgramBuilder(context: result.context)
        try builder.prepareTextLibrary()
        var constructors = 0
        var utf8Functions = 0
        var constructorDescriptors: Set<String> = []
        var utf8Descriptors: Set<String> = []
        for file in ast.files where result.context.jvmStdlibDeclarationFiles.contains(file.fileID) {
            for id in file.topLevelDecls {
                guard case let .funDecl(function) = ast.arena.decl(id),
                      let symbol = sema.bindings.declSymbol(for: id),
                      sema.symbols.symbol(symbol)?.fqName.map(result.context.interner.resolve) == ["kotlin", "String"]
                else { continue }
                let signature = try #require(sema.symbols.functionSignature(for: symbol))
                #expect(signature.receiverType == nil)
                #expect(signature.returnType == sema.types.stringType)
                let method = try #require(builder.textLibraryMethods[symbol]?.method)
                if function.isInline {
                    utf8Functions += 1
                    utf8Descriptors.insert(method.descriptor)
                    #expect(method.owner == "kotlin/text/StringsKt")
                    #expect(method.name == "String")
                    #expect(builder.inlineDeclarations[symbol] != nil)
                } else {
                    constructors += 1
                    constructorDescriptors.insert(method.descriptor)
                    #expect(method.owner == "java/lang/String")
                    #expect(method.name == "<init>")
                    #expect(builder.inlineDeclarations[symbol] == nil)
                }
            }
        }
        #expect(constructors == 8)
        #expect(utf8Functions == 2)
        #expect(constructorDescriptors == [
            "()V", "([C)V", "([CII)V", "([III)V",
            "([BLjava/nio/charset/Charset;)V", "([BIILjava/nio/charset/Charset;)V",
            "(Ljava/lang/StringBuilder;)V", "(Ljava/lang/StringBuffer;)V",
        ])
        #expect(utf8Descriptors == ["([B)Ljava/lang/String;", "([BII)Ljava/lang/String;"])
    }

    @Test
    func unusedCatalogInlineObjectsDoNotPoisonNoStdlibJVMEmission() throws {
        let result = frontend("fun answer(): Int = 42")
        try #require(!result.context.diagnostics.hasError, "\(result.diagnostics)")
        let program = try #require(result.context.jvmProgram)
        #expect(!program.classes.contains { $0.interfaces.contains("kotlin/collections/Grouping") })
        #expect(program.functions.contains { $0.reference.name == "answer" })
    }

    @Test
    func userLocalAndDefaultObjectNominalsAreStillPrepared() throws {
        let result = frontend("""
        interface Value { fun value(): Int }
        fun defaulted(value: Value = object : Value {
            override fun value(): Int = 41
        }): Int = value.value()
        fun answer(): Int {
            class Local(val value: Int)
            return defaulted() + Local(1).value
        }
        """)
        try #require(!result.context.diagnostics.hasError, "\(result.diagnostics)")
        let program = try #require(result.context.jvmProgram)
        #expect(program.classes.contains { $0.name.contains("Local") })
        #expect(program.classes.contains { $0.interfaces.contains("Value") })
    }

    @Test
    func selectedCatalogInlineObjectStillParticipatesInJVMPreparation() throws {
        let result = frontend("""
        fun adapt(iterator: () -> Iterator<Int>): Iterable<Int> =
            Iterable { iterator() }
        """)
        try #require(!result.context.diagnostics.hasError, "\(result.diagnostics)")
        let program = try #require(result.context.jvmProgram)
        #expect(program.classes.contains { $0.interfaces.contains("java/lang/Iterable") })
        #expect(!program.classes.contains { $0.interfaces.contains("kotlin/collections/Grouping") })
    }

    @Test
    func selectedResidualGroupingObjectIsInNominalReachabilityClosure() throws {
        // This consumer really selects the residual inline body. It has no
        // Grouping runtime on its explicit classpath, so inspect the semantic
        // reachability closure separately from JVM supertype validation.
        let result = frontend("""
        fun group(values: Sequence<Int>) = values.groupingBy { it }
        """)
        let ast = try #require(result.context.ast)
        _ = try #require(result.context.sema)
        let builder = try JVMProgramBuilder(context: result.context)
        try builder.prepareTextLibrary()
        let selected = builder.nominalPreparationExpressionIDs()
        #expect(selected.contains { id in
            guard case .objectLiteral = ast.arena.expr(id),
                  let file = ast.arena.exprRange(id)?.start.file else { return false }
            return result.context.sourceManager.path(of: file)
                == "<kswiftk-jvm>/sequence-grouping-by-common.kt"
        })
    }

    @Test
    func ordinaryPublicInlineCallableReferenceDoesNotPrepareFacadeBodyObject() throws {
        let result = frontend("""
        fun reference(values: Sequence<Int>): ((Int) -> Int) -> Grouping<Int, Int> =
            values::groupingBy
        """)
        let ast = try #require(result.context.ast)
        let sema = try #require(result.context.sema)
        let builder = try JVMProgramBuilder(context: result.context)
        try builder.prepareTextLibrary()
        let reference = try #require(ast.arena.exprs.indices.map {
            ExprID(rawValue: Int32($0))
        }.first { id in
            guard case .callableRef = ast.arena.expr(id),
                  let file = ast.arena.exprRange(id)?.start.file else { return false }
            return result.context.sourceManager.origin(of: file) == .user
        })
        let symbol = try #require(sema.bindings.callableReferenceBinding(for: reference)?.chosenCallee
            ?? sema.bindings.identifierSymbol(for: reference))
        let declaration = try #require(builder.inlineDeclarations[symbol])
        #expect(result.context.sourceManager.path(of: declaration.range.start.file)
            == "<kswiftk-jvm>/sequence-grouping-by-common.kt")
        #expect(!declaration.annotations.contains { KnownCompilerAnnotation.inlineOnly.matches($0.name) })
        #expect(sema.symbols.functionSignature(for: symbol)?.reifiedTypeParameterIndices.isEmpty == true)
        let selected = builder.nominalPreparationExpressionIDs()
        #expect(!selected.contains { id in
            guard case .objectLiteral = ast.arena.expr(id),
                  let file = ast.arena.exprRange(id)?.start.file else { return false }
            return result.context.sourceManager.path(of: file)
                == "<kswiftk-jvm>/sequence-grouping-by-common.kt"
        })
    }

    @Test
    func catalogExtensionsUsePropertyGetterJvmName() throws {
        let result = frontend("fun answer(): Int = 42")
        let context = result.context
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let builder = try JVMProgramBuilder(context: context)
        try builder.prepareTextLibrary()
        let expected = [
            "java": ("getJavaClass", "(Lkotlin/reflect/KClass;)Ljava/lang/Class;"),
            "kotlin": ("getKotlinClass", "(Ljava/lang/Class;)Lkotlin/reflect/KClass;"),
            "javaObjectType": ("getJavaObjectType", "(Lkotlin/reflect/KClass;)Ljava/lang/Class;"),
        ]
        var found: Set<String> = []
        for file in ast.files where context.jvmStdlibDeclarationFiles.contains(file.fileID) {
            for id in file.topLevelDecls {
                guard case let .propertyDecl(property) = ast.arena.decl(id),
                      let symbol = sema.bindings.declSymbol(for: id),
                      let entry = builder.textLibraryProperties[symbol],
                      entry.owner == "kotlin/jvm/JvmClassMappingKt"
                else { continue }
                let name = context.interner.resolve(property.name)
                guard let contract = expected[name] else { continue }
                #expect(entry.name == contract.0)
                #expect(entry.descriptor == contract.1)
                #expect(entry.isStatic)
                found.insert(name)
            }
        }
        #expect(found == Set(expected.keys))
    }
}
#endif
