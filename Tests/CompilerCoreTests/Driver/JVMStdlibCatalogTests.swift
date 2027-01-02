#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing

struct JVMStdlibCatalogTests {
    @Test(arguments: [EmitMode.jvmJar, .kirDump])
    func inputStreamReadBytesUsesItsBackendDeclaration(emit: EmitMode) throws {
        let path = "ReadBytesProbe.kt"
        let source = """
        import java.io.BufferedInputStream
        import java.io.InputStream
        fun readPlain(stream: InputStream): ByteArray = stream.readBytes()
        fun readBuffered(stream: BufferedInputStream): ByteArray = stream.readBytes()
        """
        let sources = SourceManager()
        let sourceFile = sources.addFile(path: path, contents: Data(source.utf8), origin: .user)
        let options = CompilerOptions(
            moduleName: "ReadBytesProbe", inputs: [path], outputPath: "probe",
            emit: emit, target: .hostDefault(), includeStdlib: false
        )
        let ctx = CompilationContext(
            options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        if emit.isJVM {
            try JVMPreparationPhase().run(ctx)
        }
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        try SemaPhase().run(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.message)
        try #require(errors.isEmpty, "\(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let file = try #require(ast.files.first { $0.fileID == sourceFile })
        try #require(file.topLevelDecls.count == 2)
        for declaration in file.topLevelDecls {
            guard case let .funDecl(function)? = ast.arena.decl(declaration),
                  case let .expr(body, _) = function.body
            else {
                Issue.record("Expected a readBytes expression body")
                continue
            }
            let callee = try #require(sema.bindings.callBinding(for: body)?.chosenCallee)
            if emit.isJVM {
                let symbol = try #require(sema.symbols.symbol(callee))
                let site = try #require(symbol.declSite)
                #expect(sources.path(of: site.start.file) == "<kswiftk-jvm>/byte-streams.kt")
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "io", "readBytes"])
                #expect(sema.symbols.externalLinkName(for: callee) == nil)
            } else {
                #expect(sema.symbols.externalLinkName(for: callee) == "__kk_input_stream_readAllBytes")
            }
        }
    }

    @Test(arguments: [false, true])
    func collectionConstructorAliasesHaveOneProducerAndConsumerOwner(stdlib: Bool) throws {
        let options = CompilerOptions(
            moduleName: "Catalog", inputs: stdlib ? [] : ["main.kt"], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), stdlibOnly: stdlib
        )
        let context = CompilationContext(options: options, sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        try JVMPreparationPhase().run(context)
        #expect(!context.diagnostics.hasError)
        let files = context.sourceManager.fileIDs()
        for alias in ["public typealias ArrayList<T> = java.util.ArrayList<T>", "public typealias HashSet<E> = java.util.HashSet<E>"] {
            let owners = files.filter {
                String(decoding: context.sourceManager.contents(of: $0), as: UTF8.self).contains(alias)
            }
            try #require(owners.count == 1)
            let path = context.sourceManager.path(of: owners[0])
            if stdlib {
                #expect(path.hasSuffix("/Stdlib/jvm/kotlin/collections/TypeAliases.kt"))
            } else {
                #expect(path == "<kswiftk-jvm>/collection-constructor-aliases.kt")
            }
        }
    }

    @Test
    func legacyInlineBodyOnlyCatalogEntriesContainInlineFunctions() throws {
        let entries = try JVMStdlibCatalog.manifest().declarations.filter {
            $0.legacyInlineBodyOnly == true
        }
        let expected: Set<String> = [
            "kotlin/text/CharStringPlus.kt",
            "kotlin/FloatingFlooring.kt",
            "kotlin/SignedIntegralFlooring.kt",
            "kotlin/UnsignedFlooring.kt",
            "declarations/ByteArrayInputStream.kt",
            "declarations/TextHigherOrderFunctions.kt",
            "kotlin/text/TextPrivateInlineFunctions.kt",
            "kotlin/Synchronized.kt",
            "declarations/PairFunctions.kt",
            "kotlin/collections/ListTakeLastWhile.kt",
            "kotlin/collections/PrimitiveArrayHigherOrderFunctions.kt.tmpl",
            "declarations/CollectionHigherOrderFunctions.kt",
            "declarations/ArrayIsEmptyInline.kt.tmpl",
            "declarations/SequenceHigherOrderFunctions.kt",
            "kotlin/collections/ListSortBy.kt",
            "declarations/GroupingAggregate.kt",
            "declarations/ArrayIsNotEmptyInline.kt",
        ]
        #expect(Set(entries.map(\.path)) == expected)
        #expect(entries.count == expected.count)
        for declaration in entries {
            #expect(declaration.excludeFromStdlibBuild)
            let sources = SourceManager()
            let fileID = sources.addFile(path: declaration.virtualPath,
                contents: try JVMStdlibCatalog.readDeclaration(declaration), origin: .user)
            let options = CompilerOptions(moduleName: "InlineCatalog", inputs: [declaration.virtualPath],
                outputPath: "probe", emit: .jvmJar, target: .hostDefault(), includeStdlib: false)
            let ctx = CompilationContext(options: options, sourceManager: sources,
                diagnostics: DiagnosticEngine(), interner: StringInterner())
            try LexPhase().run(ctx)
            try ParsePhase().run(ctx)
            try BuildASTPhase().run(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let file = try #require(ast.files.first { $0.fileID == fileID })
            try #require(!file.topLevelDecls.isEmpty)
            for id in file.topLevelDecls {
                guard case let .funDecl(function)? = ast.arena.decl(id) else {
                    Issue.record("Expected inline function: \(declaration.path)")
                    continue
                }
                #expect(function.isInline)
            }
        }
    }

    @Test
    func legacyLockNominalUsesConsumerSourceWithoutNativeBridge() throws {
        let declaration = try #require(JVMStdlibCatalog.manifest().declarations.first {
            $0.virtualPath == "<kswiftk-jvm>/kswiftk-lock-handle.kt"
        })
        #expect(declaration.path == "kotlin/concurrent/LockHandle.kt")
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(declaration.consumerIdentifiers == ["Lock"])
        let source = String(decoding: try JVMStdlibCatalog.readDeclaration(declaration), as: UTF8.self)
        #expect(source.contains("class Lock private constructor()"))
        #expect(!source.contains("__kk_lock_withLock"))
        for usesLock in [false, true] {
            let input = usesLock ? "fun probe(lock: kotlin.concurrent.Lock): kotlin.concurrent.Lock = lock" : "fun probe(): Int = 1"
            let sources = SourceManager()
            _ = sources.addFile(path: "Probe.kt", contents: Data(input.utf8), origin: .user)
            let options = CompilerOptions(moduleName: "Catalog", inputs: ["Probe.kt"], outputPath: "probe", emit: .jvmJar, target: .hostDefault())
            let ctx = CompilationContext(options: options, sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try JVMPreparationPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError)
            #expect(sources.containsFile(path: declaration.virtualPath) == usesLock)
            if usesLock {
                try LexPhase().run(ctx)
                try ParsePhase().run(ctx)
                try BuildASTPhase().run(ctx)
                try SemaPhase().run(ctx)
                try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                let sema = try #require(ctx.sema)
                let nominal = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "concurrent", "Lock"].map(ctx.interner.intern)))
                let site = try #require(sema.symbols.symbol(nominal)?.declSite)
                #expect(sources.path(of: site.start.file) == declaration.virtualPath)
                #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
            }
        }
    }

    @Test(arguments: [false, true])
    func sortedOrderHelpersHaveOneProducerAndConsumerOwner(stdlib: Bool) throws {
        try assertCommonSourceOwner(
            path: "kotlin/collections/IterableSortedOrder.kt",
            virtualPath: "<kswiftk-jvm>/iterable-sorted-order-common.kt",
            facade: "kotlin/collections/CollectionsKt", stdlib: stdlib
        )
    }

    @Test(arguments: [false, true])
    func pairCopyExtensionHasOneProducerAndConsumerOwner(stdlib: Bool) throws {
        try assertCommonSourceOwner(
            path: "kotlin/Pair/Pair.kt", virtualPath: "<kswiftk-jvm>/pair-copy-extension.kt",
            facade: "kotlin/PairKt", stdlib: stdlib
        )
    }

    private func assertCommonSourceOwner(path: String, virtualPath: String, facade: String, stdlib: Bool) throws {
        let manifest = try JVMStdlibCatalog.manifest()
        #expect(manifest.commonSources.filter { $0 == path }.count == 1)
        let declaration = try #require(manifest.declarations.first {
            $0.virtualPath == virtualPath
        })
        #expect(manifest.declarations.filter { $0.path == path }.count == 1)
        #expect(declaration.path == path)
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(declaration.consumerIdentifiers == nil)
        #expect(declaration.runtimeFacade == facade)
        let facades = try manifest.producerCommonSourceFacades()
        #expect(facades[path] == declaration.runtimeFacade)

        let options = CompilerOptions(
            moduleName: "Catalog", inputs: stdlib ? [] : ["main.kt"], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), stdlibOnly: stdlib
        )
        let context = CompilationContext(
            options: options, sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try JVMPreparationPhase().run(context)
        #expect(!context.diagnostics.hasError)
        let paths = context.sourceManager.fileIDs().map { context.sourceManager.path(of: $0) }
        #expect(paths.filter { $0 == declaration.virtualPath }.count == (stdlib ? 0 : 1))
        #expect(paths.filter { $0.hasSuffix("/Stdlib/" + path) }.count == (stdlib ? 1 : 0))
        let owner = try #require(context.sourceManager.fileIDs().first {
            let sourcePath = context.sourceManager.path(of: $0)
            return stdlib ? sourcePath.hasSuffix("/Stdlib/" + path) : sourcePath == declaration.virtualPath
        })
        if stdlib {
            #expect(context.jvmStdlibProducerFacades[owner] == declaration.runtimeFacade)
            #expect(!context.jvmStdlibDeclarationFiles.contains(owner))
        } else {
            #expect(context.jvmStdlibDeclarationFiles.contains(owner))
            #expect(!context.jvmConsumerEmittedStdlibFiles.contains(owner))
        }
    }

    @Test
    func legacyFunctionFacadeDoesNotRegisterInlineStubBodies() throws {
        let entries = try JVMStdlibCatalog.manifest().declarations.filter {
            $0.legacyFunctionFacade != nil
        }
        let expected = [
            "declarations/SequenceBuilder.kt": "kotlin/sequences/SequencesKt",
            "declarations/SequenceFunctions.kt": "kotlin/sequences/SequencesKt",
            "declarations/TextCollectionFunctions.kt": "kotlin/text/StringsKt",
            "declarations/TextSearchFunctions.kt": "kotlin/text/StringsKt",
            "declarations/ReversedViews.kt": "kotlin/collections/CollectionsKt",
            "declarations/ArrayFunctions.kt": "kotlin/collections/ArraysKt",
            "declarations/ArraySequenceFunctions.kt": "kotlin/collections/ArraysKt",
            "declarations/Regex.kt": "kotlin/text/StringsKt",
        ]
        let actual = Dictionary(uniqueKeysWithValues: entries.compactMap { declaration in
            declaration.legacyFunctionFacade.map { (declaration.path, $0) }
        })
        #expect(actual == expected)
        #expect(entries.allSatisfy { $0.runtimeFacade == nil })
        #expect(entries.first { $0.path == "declarations/Regex.kt" }?.legacyFunctionFacadeOverrides == ["get": "kotlin/text/jdk8/RegexExtensionsJDK8Kt"])
    }

    @Test
    func orderFactoriesUseExactPublicFacadeOverrides() throws {
        let entries = try JVMStdlibCatalog.manifest().declarations.filter {
            $0.runtimeFacade != nil && $0.legacyFunctionFacadeOverrides != nil
        }
        let declaration = try #require(entries.first)
        #expect(entries.count == 1)
        #expect(declaration.path == "kotlin/comparisons/ComparisonFactories.kt")
        #expect(declaration.runtimeFacade == "kotlin/comparisons/ComparisonsKt__ComparisonsKt")
        #expect(declaration.legacyFunctionFacadeOverrides == [
            "naturalOrder": "kotlin/comparisons/ComparisonsKt",
            "reverseOrder": "kotlin/comparisons/ComparisonsKt",
        ])
    }

    @Test
    func charDigitConversionsUseTheirPackagedSourceAndRuntimeFacade() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let declaration = try #require(manifest.declarations.first { $0.virtualPath == "<kswiftk-jvm>/char-digit-functions.kt" })
        #expect(declaration.path == "kotlin/text/CharsDigits.kt")
        #expect(declaration.runtimeFacade == "kotlin/text/CharsKt")
        #expect(declaration.excludeFromStdlibBuild)
    }

    @Test(arguments: ["kotlin/OptIn.kt", "kotlin/uuid/ExperimentalUuidApi.kt"])
    func optInUsesTheSameSourceForConsumerAndProducer(path: String) throws {
        let manifest = try JVMStdlibCatalog.manifest()
        #expect(manifest.commonSources.filter { $0 == path }.count == 1)
        let entries = manifest.declarations.filter { $0.path == path }
        #expect(entries.count == 1)
        let declaration = try #require(entries.first)
        #expect(declaration.path == path)
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        for stdlib in [false, true] {
            let options = CompilerOptions(moduleName: "Catalog", inputs: stdlib ? [] : ["main.kt"], outputPath: "/private/tmp/catalog-opt-in.jar", emit: .jvmJar, target: .hostDefault(), stdlibOnly: stdlib)
            let context = CompilationContext(options: options, sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            try JVMPreparationPhase().run(context)
            #expect(!context.diagnostics.hasError)
            let paths = context.sourceManager.fileIDs().map { context.sourceManager.path(of: $0) }
            #expect(paths.filter { $0 == declaration.virtualPath }.count == (stdlib ? 0 : 1))
            #expect(paths.filter { $0.hasSuffix("/Stdlib/" + path) }.count == (stdlib ? 1 : 0))
        }
    }

    @Test
    func overloadReturnTypeAnnotationUsesTheSameBinaryRetentionSource() throws {
        let path = "kotlin/OverloadResolutionByLambdaReturnType.kt"
        let manifest = try JVMStdlibCatalog.manifest()
        #expect(manifest.commonSources.filter { $0 == path }.count == 1)
        let declaration = try #require(manifest.declarations.first { $0.virtualPath == "<kswiftk-jvm>/m20-inference-annotations.kt" })
        #expect(declaration.path == path)
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        let source = String(decoding: try JVMStdlibCatalog.readDeclaration(declaration), as: UTF8.self)
        #expect(source.contains("@kotlin.annotation.Retention(AnnotationRetention.BINARY)"))
        #expect(source.contains("@kotlin.annotation.Target(AnnotationTarget.FUNCTION)"))
        for stdlib in [false, true] {
            let options = CompilerOptions(moduleName: "Catalog", inputs: stdlib ? [] : ["main.kt"], outputPath: "probe.jar", emit: .jvmJar, target: .hostDefault(), stdlibOnly: stdlib)
            let context = CompilationContext(options: options, sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            try JVMPreparationPhase().run(context)
            #expect(!context.diagnostics.hasError)
            let paths = context.sourceManager.fileIDs().map { context.sourceManager.path(of: $0) }
            #expect(paths.filter { $0 == declaration.virtualPath }.count == (stdlib ? 0 : 1))
            #expect(paths.filter { $0.hasSuffix("/Stdlib/" + path) }.count == (stdlib ? 1 : 0))
            #expect(!paths.contains { $0.hasSuffix("/jvm/kotlin/OverloadResolutionByLambdaReturnType.kt") })
        }
    }

    @Test(arguments: [false, true])
    func timedValueHasOneCommonSourceOwner(stdlib: Bool) throws {
        let path = "kotlin/time/TimedValue.kt"
        let manifest = try JVMStdlibCatalog.manifest()
        #expect(manifest.commonSources.filter { $0 == path }.count == 1)
        let declarations = manifest.declarations.filter { $0.path == path }
        #expect(declarations.count == 1)
        let declaration = try #require(declarations.first)
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        let options = CompilerOptions(moduleName: "Catalog", inputs: stdlib ? [] : ["main.kt"],
                                      outputPath: "probe.jar", emit: .jvmJar, target: .hostDefault(), stdlibOnly: stdlib)
        let ctx = CompilationContext(options: options, sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        try JVMPreparationPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        let paths = ctx.sourceManager.fileIDs().map { ctx.sourceManager.path(of: $0) }
        #expect(paths.filter { $0 == declaration.virtualPath }.count == (stdlib ? 0 : 1))
        #expect(paths.filter { $0.hasSuffix("/Stdlib/" + path) }.count == (stdlib ? 1 : 0))
    }

    @Test
    func declarationsArePackagedSeparatelyFromCompiledBodies() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        #expect(manifest.commonSources.contains("kotlin/Function.kt"))
        #expect(manifest.commonSources.contains("kotlin/Unit.kt"))
        let delimiters = try #require(manifest.declarations.first { $0.virtualPath == "<kswiftk-jvm>/string-delimiter-operations.kt" })
        #expect(delimiters.path == "kotlin/text/StringsDelimiterOperations.kt")
        #expect(delimiters.runtimeFacade == "kotlin/text/StringsKt")
        #expect(delimiters.excludeFromStdlibBuild)
        let base64Path = "kotlin/io/encoding/Base64.kt"
        #expect(manifest.commonSources.filter { $0 == base64Path }.count == 1)
        let base64Entries = manifest.declarations.filter { $0.path == base64Path }
        #expect(base64Entries.count == 1)
        let base64 = try #require(base64Entries.first)
        #expect(base64.commonSource == true)
        #expect(base64.excludeFromStdlibBuild)
        for declaration in manifest.declarations {
            let data = try JVMStdlibCatalog.read(declaration.path, commonSource: declaration.commonSource == true)
            #expect(!data.isEmpty)
            #expect(String(decoding: data, as: UTF8.self).contains("package "))
        }
        for stdlib in [false, true] {
            let options = CompilerOptions(moduleName: "Catalog", inputs: stdlib ? [] : ["main.kt"], outputPath: "/private/tmp/catalog.jar", emit: .jvmJar, target: .hostDefault(), stdlibOnly: stdlib)
            let context = CompilationContext(options: options, sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            try JVMPreparationPhase().run(context)
            #expect(!context.diagnostics.hasError)
            let paths = context.sourceManager.fileIDs().map { context.sourceManager.path(of: $0) }
            #expect(paths.contains("<kswiftk-jvm>/string-slices.kt") == !stdlib)
            #expect(paths.contains("<kswiftk-jvm>/stdlib-bridges.kt") == stdlib)
            #expect(paths.contains("<kswiftk-jvm>/console.kt") == !stdlib)
            #expect(paths.contains("<kswiftk-jvm>/string-nullable-floating-parsers.kt") == !stdlib)
            // The producer builds the physical Closeable.kt; consumers use the same
            // source through the facade without compiling a second copy of its body.
            #expect(paths.contains("<kswiftk-jvm>/closeable.kt") == !stdlib)
            #expect(paths.filter { $0.hasSuffix("/Stdlib/jvm/kotlin/io/Closeable.kt") }.count == (stdlib ? 1 : 0))
            #expect(paths.contains("<kswiftk-jvm>/unit.kt") == !stdlib)
            // Padding defaults are declared in the producer's original Kotlin bodies.
            #expect(paths.contains("<kswiftk-jvm>/string-padding.kt") == !stdlib)
            #expect(paths.filter { $0 == base64.virtualPath }.count == (stdlib ? 0 : 1))
            #expect(paths.filter { $0.hasSuffix("/Stdlib/" + base64Path) }.count == (stdlib ? 1 : 0))
            if !stdlib {
                #expect(!paths.contains("<kswiftk-jvm>/path-functions.kt"))
                #expect(!paths.contains("<kswiftk-jvm>/kotlin-io-path.kt"))
                #expect(!paths.contains("<kswiftk-jvm>/path-predicates.kt"))
            }
            #expect(paths.contains { $0.hasSuffix("/Stdlib/kotlin/Unit.kt") } == stdlib)
            #expect(paths.contains("<kswiftk-jvm>/char-sequence-endpoints.kt") == !stdlib)
        }
    }

    @Test
    func charsetCatalogUsesThePackagedObjectAndPreservesItsTypealias() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let object = try #require(manifest.declarations.first { $0.virtualPath == "<kswiftk-jvm>/charsets.kt" })
        #expect(object.path == "kotlin/text/Charsets.kt")
        #expect(object.excludeFromStdlibBuild)
        let alias = try #require(manifest.declarations.first { $0.virtualPath == "<kswiftk-jvm>/charset-alias.kt" })
        let aliasSource = try JVMStdlibCatalog.read(alias.path)
        #expect(String(decoding: aliasSource, as: UTF8.self).contains("typealias Charset = java.nio.charset.Charset"))
    }

    @Test(arguments: [false, true])
    func catalogPathDemandUsesUserOriginNotVirtualFileName(authored: Bool) throws {
        let sources = SourceManager()
        let path = authored ? "<kswiftk-jvm>/AuthoredPath.kt" : "RenamedBundled.kt"
        let options = CompilerOptions(moduleName: "CatalogPathDemand", inputs: [path], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false)
        let context = CompilationContext(options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner())
        _ = sources.addFile(path: path, contents: Data("import kotlin.io.Path".utf8),
            origin: authored ? .user : .residualStdlib)
        try JVMStdlibCatalog.injectDeclarations(into: context)
        for virtual in ["path-functions.kt", "kotlin-io-path.kt", "path-predicates.kt"] {
            #expect(sources.containsFile(path: "<kswiftk-jvm>/" + virtual) == authored)
        }
    }

    @Test
    func pathCatalogCapabilityIsDeclaredAndIndependentOfResourceNames() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        #expect(manifest.schemaVersion == 2)
        #expect(throws: JVMFrontendError.self) {
            try JVMStdlibCatalog.decodeManifest(Data(#"{"schemaVersion":1,"commonSources":[],"declarations":[]}"#.utf8))
        }
        let gated = manifest.declarations.filter { $0.consumerCapability == .kotlinPath }
        #expect(Set(gated.map(\.virtualPath)) == [
            "<kswiftk-jvm>/path-functions.kt",
            "<kswiftk-jvm>/kotlin-io-path.kt",
            "<kswiftk-jvm>/path-predicates.kt",
        ])
        for declaration in manifest.declarations {
            #expect(declaration.isAvailableToConsumer(usesKotlinPath: true))
            #expect(declaration.isAvailableToConsumer(usesKotlinPath: false) == (declaration.consumerCapability == nil))
        }

        let fixture = """
            [
              {"path":"Renamed.kt","virtualPath":"renamed","excludeFromStdlibBuild":true,"consumerCapability":"kotlinPath"},
              {"path":"kotlin/io/path/Lookalike.kt","virtualPath":"lookalike","excludeFromStdlibBuild":true}
            ]
            """
        let entries = try JSONDecoder().decode([JVMStdlibCatalog.Declaration].self, from: Data(fixture.utf8))
        #expect(!entries[0].isAvailableToConsumer(usesKotlinPath: false))
        #expect(entries[0].isAvailableToConsumer(usesKotlinPath: true))
        #expect(entries[1].isAvailableToConsumer(usesKotlinPath: false))
        let unknown = fixture.replacingOccurrences(of: "kotlinPath", with: "unknown")
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([JVMStdlibCatalog.Declaration].self, from: Data(unknown.utf8))
        }
    }

    @Test
    func earlyNominalHeadersAndAuthoredMemberSignaturesUseActualOwnership() {
        let sources = SourceManager()
        let options = CompilerOptions(moduleName: "CatalogHeaders", inputs: [], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false)
        let context = CompilationContext(options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner())
        let catalog = sources.addFile(path: "RenamedCatalog.kt", contents: Data(), origin: .residualStdlib)
        let otherCatalog = sources.addFile(path: "OtherCatalog.kt", contents: Data(), origin: .residualStdlib)
        let platform = sources.addFile(path: "RenamedJDK.kt", contents: Data(), origin: .residualStdlib)
        let imported = sources.addFile(path: "RenamedCoroutine.kt", contents: Data(), origin: .residualStdlib)
        let ordinaryImport = sources.addFile(path: "OrdinaryImport.kt", contents: Data(), origin: .residualStdlib)
        let fake = sources.addFile(path: "<kswiftk-jvm>/abstractList.kt", contents: Data())
        let residualLookalike = sources.addFile(path: "<kswiftk-jvm>/platform/fake.kt", contents: Data(), origin: .residualStdlib)
        context.jvmStdlibDeclarationFiles.formUnion([catalog, otherCatalog])
        let authoredOwner = ["kotlin", "collections", "AbstractList"]
        context.jvmCatalogAuthoredMemberSignatureOwners[catalog] = [authoredOwner]
        let otherOwner = ["fixture", "AnotherNominal"]
        context.jvmCatalogAuthoredMemberSignatureOwners[otherCatalog] = [otherOwner]
        context.jvmCatalogAuthoredMemberSignatureOwners[fake] = [authoredOwner]
        context.jvmJDKPlatformDeclarationFiles.insert(platform)
        let index = JVMClasspathIndex()
        index.sourceClasses[imported] = JVMClassInfo(name: "kotlinx/coroutines/Job", flags: 1,
            superclass: nil, interfaces: [], methods: [])
        index.sourceClasses[ordinaryImport] = JVMClassInfo(name: "fixture/Job", flags: 0,
            superclass: nil, interfaces: [], methods: [])
        #expect(context.jvmSemaImports == nil)
        context.jvmImports = index
        #expect(context.jvmSemaImports === index)
        #expect(context.jvmSemaImports?.importedSourceFileIDs == [imported, ordinaryImport])
        #expect(context.jvmSemaImports?.isPackagePrivateImportedClass(file: ordinaryImport) == true)
        #expect(context.jvmSemaImports?.isPackagePrivateImportedClass(file: imported) == false)
        #expect(context.jvmSemaImports?.isPackagePrivateImportedClass(file: fake) == false)
        #expect(context.jvmSemaImports?.declarationFiles.isEmpty == true)
        #expect(context.jvmSemaImports?.classpathStubFiles.isEmpty == true)
        #expect(context.needsEarlyJVMNominalHeaders(for: catalog))
        #expect(context.needsEarlyJVMNominalHeaders(for: platform))
        #expect(context.needsEarlyJVMNominalHeaders(for: imported))
        #expect(!context.needsEarlyJVMNominalHeaders(for: ordinaryImport))
        #expect(!context.needsEarlyJVMNominalHeaders(for: fake))
        #expect(!context.needsEarlyJVMNominalHeaders(for: residualLookalike))
        let owner = authoredOwner.map(context.interner.intern)
        #expect(JVMStdlibCatalog.preservesAuthoredMemberSignature(file: catalog, ownerFQName: owner, in: context))
        for unclaimed in [otherCatalog, platform, imported, ordinaryImport, fake, residualLookalike] {
            #expect(!JVMStdlibCatalog.preservesAuthoredMemberSignature(file: unclaimed, ownerFQName: owner, in: context))
        }
        #expect(JVMStdlibCatalog.preservesAuthoredMemberSignature(file: otherCatalog, ownerFQName: otherOwner.map(context.interner.intern), in: context))
        #expect(!JVMStdlibCatalog.preservesAuthoredMemberSignature(file: catalog, ownerFQName: ["fake"].map(context.interner.intern), in: context))
        #expect(!JVMStdlibCatalog.preservesAuthoredMemberSignature(file: catalog,
            ownerFQName: ["kotlin.collections", "AbstractList"].map(context.interner.intern), in: context))

        // The Sema view is the same optional owner, not a second stored attachment.
        context.jvmImports = nil
        #expect(context.jvmSemaImports == nil)
        #expect(!context.needsEarlyJVMNominalHeaders(for: imported))
        #expect(context.needsEarlyJVMNominalHeaders(for: catalog))
        #expect(context.needsEarlyJVMNominalHeaders(for: platform))
    }

    @Test
    func authoredMemberSignatureOwnersComeFromInjectedCatalogEntry() throws {
        let options = CompilerOptions(moduleName: "CatalogHeaders", inputs: [], outputPath: "probe.jar",
                                      emit: .jvmJar, target: .hostDefault(), includeStdlib: false)
        let ctx = CompilationContext(options: options, sourceManager: SourceManager(),
                                     diagnostics: DiagnosticEngine(), interner: StringInterner())
        let manifest = try JVMStdlibCatalog.manifest()
        let expected: [([String], String)] = [
            (["kotlin", "collections", "AbstractList"], "declarations/AbstractList.kt"),
            (["kotlin", "Result", "Companion"], "declarations/Result.kt"),
        ]
        try JVMStdlibCatalog.injectDeclarations(into: ctx)
        var expectedOwners: [FileID: Set<[String]>] = [:]
        for (owner, path) in expected {
            let entries = manifest.declarations.filter { $0.preserveAuthoredMemberSignaturesFor?.contains(owner) == true }
            #expect(entries.count == 1)
            let entry = try #require(entries.first)
            #expect(entry.path == path)
            let files = ctx.jvmStdlibDeclarationFiles.filter { ctx.sourceManager.path(of: $0) == entry.virtualPath }
            #expect(files.count == 1)
            let file = try #require(files.first)
            expectedOwners[file] = [owner]
            #expect(JVMStdlibCatalog.preservesAuthoredMemberSignature(file: file, ownerFQName: owner.map(ctx.interner.intern), in: ctx))
        }
        #expect(ctx.jvmCatalogAuthoredMemberSignatureOwners == expectedOwners)
    }

    @Test
    func manifestDeclarationVirtualPathsAreUnique() throws {
        let manifestURL = try JVMStdlibCatalog.resourceRoot()
            .appendingPathComponent("jvm/manifest.json")
        let manifest = try JSONDecoder().decode(
            JVMStdlibCatalog.Manifest.self,
            from: Data(contentsOf: manifestURL)
        )
        let characterTrimming = try #require(manifest.declarations.first { $0.virtualPath == "<kswiftk-jvm>/string-trim-characters.kt" })
        #expect(characterTrimming.path == "kotlin/text/StringsTrimCharacters.kt")
        #expect(characterTrimming.runtimeFacade == "kotlin/text/StringsKt")
        #expect(characterTrimming.excludeFromStdlibBuild)
        let paths = manifest.declarations.map(\.virtualPath)
        #expect(paths.count == Set(paths).count)
    }

    @Test
    func textCollectionExtensionsUseTheirPackagedInlineBodies() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let declarations = manifest.declarations.filter { $0.path.hasSuffix("/CollectionTextFunctions.kt") }
        #expect(declarations.count == 1)
        let declaration = try #require(declarations.first)
        #expect(declaration.path == "kotlin/text/CollectionTextFunctions.kt")
        #expect(declaration.runtimeFacade == "kotlin/text/StringsKt")
        #expect(declaration.excludeFromStdlibBuild)
    }

    /// KUU-4586: racing PRs re-added identical top-level contracts in different
    /// declarations files (e.g. `ByteArray.decodeToString`), which makes
    /// consumer compiles fail with "Duplicate JVM-erased callable declaration
    /// in the same package scope." Pin that no two declaration files declare
    /// the same erased package-scope signature. Mirrors
    /// `hasSameJVMErasedCallableSignature`: receiver + value parameters
    /// compared after nullability/variance erasure, with each declaration's
    /// own type parameters treated as wildcards and `@JvmName` renaming
    /// respected. Type arguments are kept (the real check compares TypeIDs).
    @Test
    func declarationsHaveNoDuplicatePackageScopeSignatures() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        var duplicates: [String] = []
        // A pair only clashes when both files are injected in the same
        // compile: excludeFromStdlibBuild entries only land in consumer
        // builds, onlyForStdlibBuild entries only in the stdlib-jar build.
        for context in ["stdlib", "consumer"] {
            var seen: [String: String] = [:]
            for declaration in manifest.declarations {
                if context == "stdlib" && declaration.excludeFromStdlibBuild == true { continue }
                if context == "consumer" && declaration.onlyForStdlibBuild == true { continue }
                let data = try JVMStdlibCatalog.readDeclaration(declaration)
                let text = String(decoding: data, as: UTF8.self)
                var package = ""
                for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
                    let line = rawLine.trimmingCharacters(in: .whitespaces)
                    if line.hasPrefix("package ") {
                        package = String(line.dropFirst(8))
                        continue
                    }
                    // `external` declarations model existing JVM surface, not
                    // implementations that could clash; the real check ignores
                    // them too.
                    guard !rawLine.hasPrefix(" ") && !rawLine.hasPrefix("\t"),
                          line.contains("fun "),
                          let funRange = line.range(of: #"^(?:(?:public|private|internal|inline|operator|infix|tailrec|suspend)\s+)*fun\s+"#, options: .regularExpression)
                    else { continue }
                    var rest = Substring(line[funRange.upperBound...])
                    // Type parameters of this declaration are wildcards.
                    var typeParams: [String] = []
                    if rest.hasPrefix("<") {
                        var angle = 0
                        var close: String.Index? = nil
                        for index in rest.indices {
                            if rest[index] == "<" { angle += 1 }
                            if rest[index] == ">" { angle -= 1 }
                            if angle == 0 { close = index; break }
                        }
                        if let close {
                            typeParams = rest[rest.index(after: rest.startIndex)..<close].split(separator: ",").map {
                                String($0.trimmingCharacters(in: .whitespaces).split(separator: ":").first ?? "")
                            }
                            rest = rest[rest.index(after: close)...].drop(while: { $0 == " " })
                        }
                    }
                    // The parameter list opens at the first `(` at paren
                    // depth 0 that follows an identifier (skips receivers
                    // like `(suspend () -> T).startCoroutine`).
                    var depth = 0
                    var open: String.Index? = nil
                    var previous = rest.startIndex
                    for index in rest.indices {
                        defer { previous = index }
                        if rest[index] == "(" {
                            if depth == 0, index > rest.startIndex,
                               rest[previous].isLetter || rest[previous].isNumber
                                   || rest[previous] == "_" || rest[previous] == ">" {
                                open = index
                                break
                            }
                            depth += 1
                        }
                        if rest[index] == ")" { depth -= 1 }
                    }
                    guard let open else { continue }
                    let head = String(rest[..<open]).trimmingCharacters(in: .whitespaces)
                    var end: String.Index? = nil
                    for index in rest[open...].indices {
                        if rest[index] == "(" { depth += 1 }
                        if rest[index] == ")" { depth -= 1 }
                        if depth == 0 { end = index; break }
                    }
                    guard let end, end > open else { continue }
                    let params = String(rest[rest.index(after: open)..<end])
                    guard let nameRange = head.range(of: #"[A-Za-z_]\w*$"#, options: .regularExpression) else { continue }
                    let name = String(head[nameRange])
                    var receiver = String(head[..<nameRange.lowerBound])
                    if receiver.hasSuffix(".") { receiver = String(receiver.dropLast()) }
                    // Keep only the erased parameter type list.
                    var pieces: [String] = []
                    depth = 0
                    var inString = false
                    var current = ""
                    for char in params {
                        if char == "\"" { inString.toggle() }
                        if !inString {
                            if char == "(" { depth += 1 }
                            if char == ")" { depth -= 1 }
                            if char == "," && depth == 0 { pieces.append(current); current = ""; continue }
                        }
                        current.append(char)
                    }
                    pieces.append(current)
                    let paramTypes = pieces.map { piece -> String in
                        var p = piece.trimmingCharacters(in: .whitespaces)
                        let isVararg = p.hasPrefix("vararg ")
                        if isVararg { p = String(p.dropFirst(7)) }
                        if let eq = p.range(of: "=") { p = String(p[..<eq.lowerBound]) }
                        if let colon = p.range(of: ":") { p = String(p[colon.upperBound...]) }
                        return isVararg ? "vararg " + p : p
                    }
                    var key = package + "/" + receiver + "." + name + "(" + paramTypes.joined(separator: ",") + ")"
                    for param in typeParams {
                        key = key.replacingOccurrences(of: #"\b"# + param + #"\b"#, with: "*", options: .regularExpression)
                    }
                    key = key.replacingOccurrences(of: #"\b(out|in)\s+"#, with: "", options: .regularExpression)
                    key = key.replacingOccurrences(of: "?", with: "")
                    key = key.replacingOccurrences(of: " ", with: "")
                    key = key.replacingOccurrences(of: #"\bkotlin\.(?:collections\.|sequences\.|ranges\.|text\.)?(?=[A-Z])"#, with: "", options: .regularExpression)
                    if let owner = seen[key] {
                        duplicates.append(key + " in " + declaration.path + " duplicates " + owner)
                    } else {
                        seen[key] = declaration.path
                    }
                }
            }
        }
        #expect(duplicates.isEmpty, "\(duplicates)")
    }

    enum AccessorBodyLocation: String, CaseIterable, Sendable {
        case externalFacade
        case genericReceiverInExternalFacade
        case producer
        case consumerEmitted
        case catalogWithoutFacade
        case facadePathWithoutInjectedOwnership
        case inlineProperty
        case inlineGetter
        case inferredPropertyType
        case user
    }

    @Test(arguments: AccessorBodyLocation.allCases)
    func onlyExplicitNonInlineFacadeExtensionAccessorsSkipBodyChecking(
        location: AccessorBodyLocation
    ) throws {
        let source = switch location {
        case .genericReceiverInExternalFacade:
            "val <T> T.facadeProbe: Int get() = unavailableProducerImplementation()"
        case .inlineProperty:
            "inline val String.facadeProbe: Int get() = unavailableProducerImplementation()"
        case .inlineGetter:
            "val String.facadeProbe: Int inline get() = unavailableProducerImplementation()"
        case .inferredPropertyType:
            "val String.facadeProbe get() = unavailableProducerImplementation()"
        default:
            "val String.facadeProbe: Int get() = unavailableProducerImplementation()"
        }

        // Use a real facade's virtual path but supply a tiny stand-alone source.
        // This models the source manager state after JVM preparation without
        // requiring an official JVM classpath or building the stdlib producer.
        let userFile = location == .user
        let path = switch location {
        case .user: "UserAccessor.kt"
        case .catalogWithoutFacade: "<kswiftk-jvm>/console.kt"
        default: "<kswiftk-jvm>/files.kt"
        }
        let sourceManager = SourceManager()
        let file = sourceManager.addFile(
            path: path, contents: Data(source.utf8), origin: userFile ? .user : .residualStdlib
        )
        if location == .externalFacade || location == .genericReceiverInExternalFacade {
            _ = sourceManager.addFile(
                path: "ReadFacadeAccessor.kt",
                contents: Data("fun readFacadeValue(): Int = \"x\".facadeProbe".utf8),
                origin: .user
            )
        }
        let options = CompilerOptions(
            moduleName: "CatalogAccessorProbe", inputs: [path], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false,
            stdlibOnly: location == .producer
        )
        let context = CompilationContext(
            options: options, sourceManager: sourceManager,
            diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        if !userFile {
            context.jvmStdlibDeclarationFiles.insert(file)
            if location != .catalogWithoutFacade && location != .facadePathWithoutInjectedOwnership {
                context.externalJVMFacadeFiles.insert(file)
            }
        }
        if location == .consumerEmitted {
            context.jvmConsumerEmittedStdlibFiles.insert(file)
        }
        try LexPhase().run(context)
        try ParsePhase().run(context)
        try BuildASTPhase().run(context)
        try SemaPhase().run(context)

        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        switch location {
        case .externalFacade, .genericReceiverInExternalFacade:
            #expect(errors.isEmpty, "\(errors)")
        default:
            #expect(errors.contains {
                $0.code == "KSWIFTK-SEMA-0023"
                    && $0.message.contains("unavailableProducerImplementation")
            }, "\(errors)")
        }
    }

    @Test(arguments: [false, true])
    func injectedFacadeMetadataTracksOnlyActualDeclarationFiles(stdlibOnly: Bool) throws {
        let options = CompilerOptions(
            moduleName: "CatalogFacadeMetadata", inputs: ["main.kt"], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false, stdlibOnly: stdlibOnly
        )
        let sources = SourceManager()
        let context = CompilationContext(
            options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        let userFile = sources.addFile(
            path: "main.kt", contents: Data("fun probe(): Int = 1".utf8), origin: .user
        )
        let lookalike = sources.addFile(
            path: "<kswiftk-jvm>/m20-arrays-utility-lookalike.kt",
            contents: Data("package probe\nfun lookalike(): Int = 2".utf8), origin: .user
        )
        #expect(context.jvmTextLibraryBindings.isEmpty)
        #expect(context.externalJVMFacadeFiles.isEmpty)
        try JVMStdlibCatalog.injectDeclarations(into: context)
        let declarations = try JVMStdlibCatalog.manifest().declarations
        let facadePaths = Set(declarations.compactMap {
            $0.runtimeFacade != nil ? $0.virtualPath : nil
        })
        let expected = Set(context.jvmStdlibDeclarationFiles.filter {
            facadePaths.contains(sources.path(of: $0))
        })
        #expect(context.externalJVMFacadeFiles == expected)
        #expect(!context.externalJVMFacadeFiles.contains(userFile))
        let declarationsByPath = Dictionary(uniqueKeysWithValues: declarations.map { ($0.virtualPath, $0) })
        let expectedBindings = context.jvmStdlibDeclarationFiles.filter { file in
            guard let entry = declarationsByPath[sources.path(of: file)] else { return false }
            return entry.runtimeFacade != nil || entry.legacyFunctionFacade != nil
                || entry.legacyTextLibraryBinding != nil || entry.companionSingletonField != nil
                || (entry.excludeFromStdlibBuild && entry.legacyInlineBodyOnly == true)
        }
        #expect(Set(context.jvmTextLibraryBindings.keys) == Set(expectedBindings))
        #expect(!expectedBindings.isEmpty)
        #expect(context.jvmTextLibraryBindings[userFile] == nil)
        #expect(context.jvmTextLibraryBindings[lookalike] == nil)
        for file in expectedBindings {
            let actual = try #require(context.jvmTextLibraryBindings[file])
            let manifestEntry = try #require(declarationsByPath[sources.path(of: file)])
            #expect(actual.companionSingletonField == manifestEntry.companionSingletonField)
            #expect(actual.runtimeFacade == manifestEntry.runtimeFacade)
            #expect(actual.legacyFunctionFacade == manifestEntry.legacyFunctionFacade)
            #expect(actual.legacyFunctionFacadeOverrides == manifestEntry.legacyFunctionFacadeOverrides)
            #expect(actual.legacyTextLibraryBinding == manifestEntry.legacyTextLibraryBinding)
            #expect(actual.inlineBodyOnly == (manifestEntry.excludeFromStdlibBuild && manifestEntry.legacyInlineBodyOnly == true))
            #expect(actual.publicInlineFacadeReferences == (manifestEntry.publicInlineFacadeReferences == true))
        }
        if !stdlibOnly {
            #expect(!expected.isEmpty)
        }
    }

    @Test
    func textWindowExtensionsUseTheirPackagedSourceAndRuntimeFacade() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let declarations = manifest.declarations.filter { $0.path.hasSuffix("/TextWindows.kt") }
        #expect(declarations.count == 1)
        let declaration = try #require(declarations.first)
        #expect(declaration.path == "kotlin/text/TextWindows.kt")
        #expect(declaration.runtimeFacade == "kotlin/text/StringsKt")
        #expect(declaration.excludeFromStdlibBuild)
    }

    @Test(arguments: [
        ("fun test() = ('a'..'g').reversed()", "<kswiftk-jvm>/char-progression-functions.kt", true),
        ("fun test() = (1..5L).reversed()", "<kswiftk-jvm>/int-progression-functions.kt", true),
        ("fun test() = (1..5).reversed()", "<kswiftk-jvm>/int-progression-functions.kt", true),
        ("fun test(amount: Int) = 1..5 step amount", "<kswiftk-jvm>/int-progression-functions.kt", true),
        ("fun test(amount: Int) = (1..5).step(amount)", "<kswiftk-jvm>/int-progression-functions.kt", true),
        ("fun test(amount: Int) = (1..<5).step(amount)", "<kswiftk-jvm>/int-progression-functions.kt", true),
        ("fun test() = (1..5).toString()", "<kswiftk-jvm>/int-progression-functions.kt", false),
        ("fun step(x: Int) = x; fun test() = step(1)", "<kswiftk-jvm>/int-progression-functions.kt", false),
        ("fun test() = listOf(1, 2).reversed()", "<kswiftk-jvm>/int-progression-functions.kt", false),
        ("fun test() = ('a'..'g').toString()", "<kswiftk-jvm>/char-progression-functions.kt", false),
    ])
    func rangeLiteralContextLoadsOnlyReferencedProgressionDeclarations(
        source: String, declarationPath: String, expected: Bool
    ) throws {
        let options = CompilerOptions(
            moduleName: "Catalog", inputs: ["main.kt"], outputPath: "/private/tmp/catalog.jar",
            emit: .jvmJar, target: .hostDefault(), stdlibOnly: false
        )
        let context = CompilationContext(
            options: options, sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        _ = context.sourceManager.addFile(
            path: "main.kt", contents: Data(source.utf8), origin: .user
        )
        try JVMStdlibCatalog.injectDeclarations(into: context)
        #expect(context.sourceManager.containsFile(path: declarationPath) == expected)
    }

    @Test(arguments: [false, true])
    func nominalNamesUsesExplicitOwnershipInsteadOfVirtualPaths(stdlib: Bool) throws {
        let sources = SourceManager()
        let options = CompilerOptions(moduleName: "CatalogOwnership", inputs: [], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), stdlibOnly: stdlib)
        let context = CompilationContext(options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner())
        let catalog = Data("package catalog\nclass Real {}\ntypealias Alias = Real".utf8)
        let original = sources.addFile(path: "<kswiftk-jvm>/owned.kt", contents: catalog, origin: .residualStdlib)
        let renamed = sources.addFile(path: "RenamedCatalog.kt", contents: catalog, origin: .residualStdlib)
        let platformSource = Data("package java.example\ninterface Actual {}".utf8)
        let platformOriginal = sources.addFile(path: "<kswiftk-jvm>/platform/java/example/Actual.kt",
            contents: platformSource, origin: .residualStdlib)
        let platformRenamed = sources.addFile(path: "RenamedPlatform.kt",
            contents: platformSource, origin: .residualStdlib)
        _ = sources.addFile(path: "<kswiftk-jvm>/spoof.kt",
            contents: Data("package spoof\nclass UserPrefix {}".utf8), origin: .user)
        _ = sources.addFile(path: "<kswiftk-jvm>/unowned.kt",
            contents: Data("package spoof\nclass ResidualPrefix {}".utf8), origin: .residualStdlib)
        _ = sources.addFile(path: "<kswiftk-jvm-import>/Imported.kt",
            contents: Data("package imported\nclass ClasspathStub {}".utf8), origin: .residualStdlib)
        _ = sources.addFile(path: "Producer.kt",
            contents: Data("package authored\nclass Producer {}".utf8), origin: .user)
        context.jvmStdlibDeclarationFiles.insert(original)
        context.jvmJDKPlatformDeclarationFiles.insert(platformOriginal)
        let before = try JVMStdlibCatalog.nominalNames(in: context)
        context.jvmStdlibDeclarationFiles.remove(original)
        context.jvmStdlibDeclarationFiles.insert(renamed)
        context.jvmJDKPlatformDeclarationFiles.remove(platformOriginal)
        context.jvmJDKPlatformDeclarationFiles.insert(platformRenamed)
        let after = try JVMStdlibCatalog.nominalNames(in: context)
        var expected: Set<String> = ["catalog/Real", "catalog/Alias", "java/example/Actual"]
        if stdlib { expected.formUnion(["spoof/UserPrefix", "authored/Producer"]) }
        #expect(before == expected)
        #expect(after == expected)
    }

    @Test
    func jdkPlatformInjectionRecordsEveryOwnedSourceFile() throws {
        let options = CompilerOptions(moduleName: "PlatformOwnership", inputs: [], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), stdlibOnly: true)
        let context = CompilationContext(options: options, sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(), interner: StringInterner())
        let imports = JVMClasspathIndex()
        try imports.injectJDKPathPlatformDeclarations(into: context)
        try imports.injectJDKPlatformDeclarations(into: context)
        try imports.injectJDKStreamPlatformDeclarations(into: context)
        let actualFiles = Set(context.sourceManager.fileIDs())
        try #require(!actualFiles.isEmpty)
        #expect(context.jvmJDKPlatformDeclarationFiles == actualFiles)
        #expect(Set(imports.sourceClasses.keys) == actualFiles)
        #expect(context.jvmStdlibDeclarationFiles.isEmpty)
        let names = try JVMStdlibCatalog.nominalNames(in: context)
        #expect(names.contains("java/nio/file/Path"))
        #expect(names.contains("java/io/PrintStream"))
        #expect(names.contains("java/util/stream/Stream"))
    }

    @Test
    func nominalNamesIncludeTypeAliases() throws {
        let options = CompilerOptions(moduleName: "Catalog", inputs: ["main.kt"], outputPath: "/private/tmp/catalog.jar", emit: .jvmJar, target: .hostDefault(), stdlibOnly: false)
        let context = CompilationContext(options: options, sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        try JVMPreparationPhase().run(context)
        #expect(!context.diagnostics.hasError)
        let names = try JVMStdlibCatalog.nominalNames(in: context)
        #expect(names.contains("java/lang/IllegalArgumentException"))
        #expect(names.contains("java/lang/IllegalAccessException"))
        #expect(names.contains("kotlin/text/Charset"))
    }

    @Test
    func producerFacadeUsesOneManifestOwnerAndRejectsConflicts() throws {
        let source = """
        {"schemaVersion":2,"commonSources":["Shared.kt"],"declarations":[
          {"path":"Shared.kt","virtualPath":"a","commonSource":true,"excludeFromStdlibBuild":true,"runtimeFacade":"kotlin/SharedKt"},
          {"path":"Shared.kt","virtualPath":"b","commonSource":true,"excludeFromStdlibBuild":true,"runtimeFacade":"kotlin/SharedKt"},
          {"path":"ConsumerOnly.kt","virtualPath":"c","commonSource":true,"excludeFromStdlibBuild":true,"runtimeFacade":"kotlin/OtherKt"},
          {"path":"Shared.kt","virtualPath":"d","excludeFromStdlibBuild":true,"runtimeFacade":"kotlin/PlatformKt"}
        ]}
        """
        let manifest = try JSONDecoder().decode(JVMStdlibCatalog.Manifest.self, from: Data(source.utf8))
        #expect(try manifest.producerCommonSourceFacades() == ["Shared.kt": "kotlin/SharedKt"])
        let conflict = source.replacingOccurrences(of: #"{"path":"Shared.kt","virtualPath":"b","commonSource":true,"excludeFromStdlibBuild":true,"runtimeFacade":"kotlin/SharedKt"}"#, with: #"{"path":"Shared.kt","virtualPath":"b","commonSource":true,"excludeFromStdlibBuild":true,"runtimeFacade":"kotlin/ConflictingKt"}"#)
        let invalid = try JSONDecoder().decode(JVMStdlibCatalog.Manifest.self, from: Data(conflict.utf8))
        #expect(throws: JVMFrontendError.self) { try invalid.producerCommonSourceFacades() }
    }

    @Test
    func producerInjectionRetainsCommonManifestFacades() throws {
        let options = CompilerOptions(moduleName: "Catalog", inputs: [], outputPath: "probe.jar", emit: .jvmJar, target: .hostDefault(), stdlibOnly: true)
        let context = CompilationContext(options: options, sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        let manifest = try JVMStdlibCatalog.manifest()
        let expected = try manifest.producerCommonSourceFacades()
        let root = try JVMStdlibCatalog.resourceRoot()
        try JVMPreparationPhase().injectJVMStdlibSources(context)
        var expectedPaths: [String: String] = [:]
        for (path, facade) in expected {
            if path.hasSuffix(BundledStdlibTemplate.fileSuffix) {
                let contents = try JVMStdlibCatalog.read(path, commonSource: true)
                for expansion in try BundledStdlibTemplate.expand(contents, at: path) {
                    expectedPaths[root.appendingPathComponent(expansion.relativePath + ".kt").path] = facade
                }
            } else {
                expectedPaths[root.appendingPathComponent(path).path] = facade
            }
        }
        let actual = Dictionary(uniqueKeysWithValues: context.jvmStdlibProducerFacades.map {
            (context.sourceManager.path(of: $0.key), $0.value)
        })
        #expect(!actual.isEmpty)
        #expect(actual == expectedPaths)
    }

    @Test
    func producerFileIdentityUsesManifestFacadeWithoutChangingSourceName() throws {
        let path = "DistinctSource.kt"
        let sources = SourceManager()
        let sourceFile = sources.addFile(path: path, contents: Data(), origin: .user)
        let otherFile = sources.addFile(path: "OrdinarySource.kt", contents: Data(), origin: .user)
        let options = CompilerOptions(moduleName: "Catalog", inputs: [], outputPath: "probe.jar", emit: .jvmJar, target: .hostDefault(), stdlibOnly: true)
        let context = CompilationContext(options: options, sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner())
        context.jvmStdlibProducerFacades[sourceFile] = "kotlin/collections/ArraysKt"
        func ast(_ file: FileID, annotations: [AnnotationNode] = []) -> ASTFile {
            ASTFile(fileID: file, packageFQName: ["kotlin", "collections"].map(context.interner.intern),
                    imports: [], topLevelDecls: [], scriptBody: [], annotations: annotations)
        }
        let identity = try JVMProgramBuilder.fileIdentity(for: ast(sourceFile), context: context)
        #expect(identity.0 == "kotlin/collections/ArraysKt")
        #expect(identity.1 == path)
        #expect(!identity.2)
        #expect(try JVMProgramBuilder.fileIdentity(for: ast(otherFile), context: context).0 == "kotlin/collections/OrdinarySourceKt")
        let matching = AnnotationNode(name: "kotlin.jvm.JvmName", arguments: ["\"ArraysKt\""], useSiteTarget: "file")
        #expect(try JVMProgramBuilder.fileIdentity(for: ast(sourceFile, annotations: [matching]), context: context).0 == identity.0)
        let wrong = AnnotationNode(name: "kotlin.jvm.JvmName", arguments: ["\"WrongKt\""], useSiteTarget: "file")
        #expect(throws: JVMFrontendError.self) {
            try JVMProgramBuilder.fileIdentity(for: ast(sourceFile, annotations: [wrong]), context: context)
        }
        context.jvmStdlibProducerFacades[sourceFile] = "kotlin/collections/unsigned/UArraysKt"
        #expect(throws: JVMFrontendError.self) {
            try JVMProgramBuilder.fileIdentity(for: ast(sourceFile), context: context)
        }
        let packageOverride = AnnotationNode(name: "kotlin.jvm.JvmPackageName", arguments: ["\"kotlin.collections.unsigned\""], useSiteTarget: "file")
        #expect(try JVMProgramBuilder.fileIdentity(for: ast(sourceFile, annotations: [packageOverride]), context: context).0 == "kotlin/collections/unsigned/UArraysKt")
    }

    @Test(arguments: [false, true])
    func textOperationFallbackTracksOnlyCatalogOwnership(stdlibOnly: Bool) throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let expectedPaths: Set<String> = [
            "declarations/Text.kt",
            "kotlin/text/StringsReversal.kt",
            "declarations/TextRuntimeFunctions.kt",
            "kotlin/text/TextFolds.kt",
            "kotlin/text/TextMapping.kt",
            "kotlin/text/TextFiltering.kt",
            "kotlin/text/TextPredicateSlices.kt",
            "kotlin/text/TextWindows.kt",
            "kotlin/text/CollectionTextFunctions.kt",
            "kotlin/text/TextQuantifiers.kt",
            "kotlin/text/TextListMaterialization.kt",
            "kotlin/text/TextSetMaterialization.kt",
            "kotlin/text/TextVisiting.kt",
            "kotlin/text/TextPredicateSearch.kt",
            "kotlin/text/TextLastIndex.kt",
            "declarations/TextIndexing.kt",
            "declarations/TextPlatform.kt",
        ]
        let marked = manifest.declarations.filter { $0.textOperationFallback == true }
        #expect(Set(marked.map(\.path)) == expectedPaths)
        #expect(marked.count == expectedPaths.count)

        let sources = SourceManager()
        let userFile = sources.addFile(
            path: "<kswiftk-jvm>/text-unowned.kt",
            contents: Data("fun probe(): Int = 1".utf8), origin: .user
        )
        let options = CompilerOptions(
            moduleName: "TextOperationProvenance", inputs: ["main.kt"], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false, stdlibOnly: stdlibOnly
        )
        let context = CompilationContext(
            options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        #expect(context.jvmTextOperationFallbackFiles.isEmpty)
        try JVMStdlibCatalog.injectDeclarations(into: context)
        let markedVirtualPaths = Set(marked.map(\.virtualPath))
        let expected = Set(context.jvmStdlibDeclarationFiles.filter {
            markedVirtualPaths.contains(sources.path(of: $0))
        })
        #expect(context.jvmTextOperationFallbackFiles == expected)
        #expect(!context.jvmTextOperationFallbackFiles.contains(userFile))
        #expect(expected.count == (stdlibOnly ? 1 : 16))
    }

    @Test
    func strictBooleanParsersUseTheirPackagedStringsFacade() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let declaration = try #require(manifest.declarations.first { $0.virtualPath == "<kswiftk-jvm>/strict-boolean-parsing.kt" })
        #expect(declaration.path == "kotlin/text/StringsParsingBoolean.kt")
        #expect(declaration.runtimeFacade == "kotlin/text/StringsKt")
        #expect(declaration.excludeFromStdlibBuild)
    }
}
#endif
