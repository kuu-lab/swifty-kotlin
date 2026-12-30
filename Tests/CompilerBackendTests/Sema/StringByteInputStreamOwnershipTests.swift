@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringByteInputStreamOwnershipTests {
    private let sourcePath = "__bundled_native/StringByteInputStream.kt"
    private let link = "__kk_string_byteInputStream_flat"

    private func catalog(profile: StdlibProfile) throws -> (path: String, contents: Data) {
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasm.contains { $0.path == sourcePath })
        return try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first { $0.path == sourcePath })
    }

    private func addConsumer(to ctx: CompilationContext, path: String) {
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import java.io.ByteArrayInputStream
            import kotlin.io.byteInputStream as stream

            fun whole(text: String): ByteArrayInputStream = text.stream()
            private fun String.byteInputStream(): Int = length
            fun local(text: String): Int = text.byteInputStream()
            """.utf8))
    }

    private func factory(in ctx: CompilationContext) throws -> SymbolID {
        let sema = try #require(ctx.sema)
        let stream = try #require(ctx.symbol("java.io.ByteArrayInputStream"))
        let result = sema.types.make(.classType(ClassType(classSymbol: stream, args: [], nullability: .nonNull)))
        let rows = sema.symbols.lookupAll(fqName: ["kotlin", "io", "byteInputStream"].map(ctx.interner.intern)).filter {
            guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
            return signature.receiverType == sema.types.stringType && signature.parameterTypes.isEmpty
        }
        try #require(rows.count == 1)
        let symbol = rows[0]
        #expect(sema.symbols.functionSignature(for: symbol)?.returnType == result)
        #expect(sema.symbols.externalLinkName(for: symbol) == link)
        return symbol
    }

    private func verify(_ ctx: CompilationContext, authored: Bool, imported: Bool = false) throws {
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbol = try factory(in: ctx)
        if imported {
            #expect(sema.symbols.isImportedStdlibSymbol(symbol))
        } else if authored {
            let origin = sema.symbols.symbol(symbol)?.declSite.map { ctx.sourceManager.path(of: $0.start.file) }
            #expect(origin == sourcePath && !sema.symbols.isSyntheticStubSymbol(symbol))
        } else {
            #expect(sema.symbols.isSyntheticStubSymbol(symbol))
        }
        let ast = try #require(ctx.ast)
        let expression = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
            guard case let .funDecl(fun) = ast.arena.decl(decl),
                  ctx.interner.resolve(fun.name) == "whole", case let .expr(expr, _) = fun.body else { return nil }
            return expr
        }.first)
        #expect(sema.bindings.callBinding(for: expression)?.chosenCallee == symbol)
        let localExpression = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
            guard case let .funDecl(fun) = ast.arena.decl(decl),
                  ctx.interner.resolve(fun.name) == "local", case let .expr(expr, _) = fun.body else { return nil }
            return expr
        }.first)
        let local = try #require(sema.bindings.callBinding(for: localExpression)?.chosenCallee)
        #expect(local != symbol)
        #expect(sema.symbols.functionSignature(for: local)?.returnType == sema.types.intType)
        #expect(sema.symbols.externalLinkName(for: local) == nil)
        #expect(!sema.symbols.isSyntheticStubSymbol(local))
        try LoweringPhase().run(ctx)
        let module = try #require(ctx.kir)
        let body = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
            guard case let .function(function) = entry, ctx.interner.resolve(function.name) == "whole" else { return nil }
            return function
        }.first).body
        let calls = body.filter {
            guard case let .call(_, callee, args, _, canThrow, thrown, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == link && args.count == 1 && !canThrow && thrown == nil
        }
        #expect(calls.count == 1)
    }

    @Test(arguments: StdlibProfile.allCases)
    func actualNativeSourceAndLegacyTargetsKeepUtf8Factory(profile: StdlibProfile) throws {
        let file = try catalog(profile: profile)
        for (target, authored) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let path = "/virtual/string-byte-input-factory.kt"
            let ctx = CompilationContext(options: CompilerOptions(moduleName: "StringByteInputFactory",
                inputs: [path], outputPath: "unused.kir", emit: .kirDump, target: target,
                includeStdlib: false, allowDefaultStdlibLibrary: false, stdlibProfile: profile),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            addConsumer(to: ctx, path: path)
            if authored {
                _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
            }
            try verify(ctx, authored: authored)
        }
    }

    @Test(arguments: [false, true])
    func currentAndLegacyPrivateArtifactKeepOneFactory(authored: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("StringByteInputFactory.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "StringByteInputFactory",
            emit: .library, outputPath: artifact.path, includeStdlib: false, stdlibOnly: true)
        if authored {
            let file = try catalog(profile: .minimal)
            _ = producer.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
        } else {
            _ = producer.sourceManager.addFile(path: "__bundled_native/StringByteInputLegacy.kt",
                contents: Data("package kotlin.io\npublic fun stringByteInputLegacyMarker(): Int = 1".utf8), origin: .bundledStdlib)
        }
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        let symbol = try factory(in: producer)
        #expect(sema.symbols.isSyntheticStubSymbol(symbol) == !authored)
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(with:
            Data(contentsOf: artifact.appendingPathComponent("manifest.json"))) as? [String: Any])
        let metadata = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: artifact.appendingPathComponent(metadata)))
        let matching = records.filter { $0.fqName == "kotlin.io.byteInputStream" && $0.externalLinkName == link }
        #expect(matching.count <= 1)
        if authored { #expect(matching.count == 1) }
        let path = "/virtual/string-byte-input-artifact-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, stdlibLibraryPath: artifact.path)
        addConsumer(to: ctx, path: path)
        try verify(ctx, authored: false, imported: !matching.isEmpty)
    }
}
