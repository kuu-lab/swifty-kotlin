@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ReaderReadTextSourceOwnershipTests {
    private let sourcePath = "__bundled_native/ReaderText.kt"
    private let link = "__kk_reader_readText"

    private func library(profile: StdlibProfile) throws -> (path: String, contents: Data) {
        let sources = try BundledStdlib.collectBundledStdlibSources(profile: profile)
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasm.contains { $0.path == sourcePath })
        return try #require(sources.first { $0.path == sourcePath })
    }

    private func addConsumer(to ctx: CompilationContext, path: String) {
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import java.io.Reader
            import kotlin.io.readText as readRemaining

            fun readAll(reader: Reader): String = reader.readRemaining()
            fun readDirect(reader: Reader): String = reader.readText()
            """.utf8))
    }

    private func verify(
        _ ctx: CompilationContext, source: Bool, imported: Bool
    ) throws {
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let reader = try #require(ctx.symbol("java.io.Reader"))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: reader, args: [], nullability: .nonNull)))
        let name = ["kotlin", "io", "readText"].map(ctx.interner.intern)
        let candidates = sema.symbols.lookupAll(fqName: name).filter {
            sema.symbols.functionSignature(for: $0)?.receiverType == receiver
        }
        try #require(candidates.count == 1)
        let declaration = candidates[0]
        #expect(sema.symbols.externalLinkName(for: declaration) == link)
        let signature = try #require(sema.symbols.functionSignature(for: declaration))
        #expect(signature.parameterTypes.isEmpty)
        #expect(signature.returnType == sema.types.stringType)
        #expect(signature.valueParameterHasDefaultValues.isEmpty && signature.valueParameterIsVararg.isEmpty)
        if imported {
            #expect(sema.symbols.isImportedStdlibSymbol(declaration))
        } else if source {
            #expect(sema.symbols.symbol(declaration)?.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == sourcePath)
            #expect(!sema.symbols.isSyntheticStubSymbol(declaration))
        } else {
            #expect(sema.symbols.isSyntheticStubSymbol(declaration))
        }
        let ast = try #require(ctx.ast)
        for function in ["readAll", "readDirect"] {
            let body = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
                guard case let .funDecl(fun) = ast.arena.decl(decl),
                      ctx.interner.resolve(fun.name) == function,
                      case let .expr(expr, _) = fun.body else { return nil }
                return expr
            }.first)
            let chosen = try #require(sema.bindings.callBinding(for: body)?.chosenCallee)
            let realAlias = function == "readDirect" && source
                && sema.symbols.symbol(chosen)?.flags.contains(.extensionMemberAlias) == true
                && sema.symbols.functionSignature(for: chosen) == signature
                && sema.symbols.externalLinkName(for: chosen) == link
            #expect(chosen == declaration || realAlias)
        }
        try LoweringPhase().run(ctx)
        let module = try #require(ctx.kir)
        for name in ["readAll", "readDirect"] {
            let function = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
                guard case let .function(function) = entry, ctx.interner.resolve(function.name) == name
                else { return nil }
                return function
            }.first)
            let linked = function.body.filter {
                guard case let .call(_, callee, arguments, _, canThrow, thrown, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == link && arguments.count == 1 && canThrow && thrown != nil
            }
            #expect(linked.count == 1)
        }
    }

    @Test(arguments: StdlibProfile.allCases)
    func nativeCatalogOwnsOnlyRealSourceWhileBareAndWasmKeepFallback(profile: StdlibProfile) throws {
        let file = try library(profile: profile)
        for (target, authored) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let path = "/virtual/reader-consumer.kt"
            let ctx = CompilationContext(options: CompilerOptions(moduleName: "ReaderTextOwnership",
                inputs: [path], outputPath: "unused.kir", emit: .kirDump, target: target,
                includeStdlib: false, allowDefaultStdlibLibrary: false, stdlibProfile: profile),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            addConsumer(to: ctx, path: path)
            if authored {
                _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
            }
            try verify(ctx, source: authored, imported: false)
        }
    }

    @Test(arguments: [false, true])
    func actualCurrentAndLegacyProducerArtifactKeepCheckedLink(authored: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("ReaderText.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "ReaderText", emit: .library,
            outputPath: artifact.path, includeStdlib: false, stdlibOnly: true)
        if authored {
            let file = try library(profile: .minimal)
            _ = producer.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
        } else {
            _ = producer.sourceManager.addFile(path: "__bundled_native/ReaderLegacyMarker.kt",
                contents: Data("package kotlin.io\npublic fun readerLegacyMarker(): Int = 1".utf8),
                origin: .bundledStdlib)
        }
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        let symbols = sema.symbols.lookupAll(fqName: ["kotlin", "io", "readText"].map(producer.interner.intern))
            .filter { sema.symbols.externalLinkName(for: $0) == link }
        try #require(symbols.count == 1)
        #expect(sema.symbols.isSyntheticStubSymbol(symbols[0]) == !authored)
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(with:
            Data(contentsOf: artifact.appendingPathComponent("manifest.json"))) as? [String: Any])
        let path = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: artifact.appendingPathComponent(path)))
        let linked = records.filter { $0.fqName == "kotlin.io.readText"
            && $0.receiverOwnerFQName == "java.io.Reader" && $0.externalLinkName == link }
        #expect(linked.count <= 1)
        if authored { #expect(linked.count == 1) }

        let user = "/virtual/reader-artifact-consumer.kt"
        let ctx = makeCompilationContext(inputs: [user], includeStdlib: false, stdlibLibraryPath: artifact.path)
        addConsumer(to: ctx, path: user)
        try verify(ctx, source: false, imported: !linked.isEmpty)
    }
}
