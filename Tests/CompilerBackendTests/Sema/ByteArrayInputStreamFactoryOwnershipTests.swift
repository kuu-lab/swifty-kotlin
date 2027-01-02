@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ByteArrayInputStreamFactoryOwnershipTests {
    private let sourcePath = "__bundled_kotlin/io/ByteArrayInputStreamFactory.kt"
    private let defaultLink = "__kk_bytearray_inputStream"
    private let rangeLink = "__kk_bytearray_inputStream_range"

    private func catalog(profile: StdlibProfile) throws -> (path: String, contents: Data) {
        let wasm = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile,
            forWasmTarget: true).first { $0.path == sourcePath })
        let native = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        #expect(wasm.contents == native.contents)
        return native
    }

    private func addConsumer(to ctx: CompilationContext, path: String) {
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import java.io.ByteArrayInputStream
            import kotlin.io.inputStream as stream

            fun whole(bytes: ByteArray): ByteArrayInputStream = bytes.stream()
            fun ranged(bytes: ByteArray): ByteArrayInputStream = bytes.stream(offset = 1, length = 2)
            // The checked link, not a raw/unthrowing view, must handle this.
            fun invalidRange(bytes: ByteArray): ByteArrayInputStream = bytes.stream(length = 99, offset = 1)
            """.utf8))
    }

    private func factories(in ctx: CompilationContext) throws -> [(SymbolID, FunctionSignature)] {
        let sema = try #require(ctx.sema)
        let byteArray = try #require(ctx.symbol("kotlin.ByteArray"))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: byteArray, args: [], nullability: .nonNull)))
        let name = ["kotlin", "io", "inputStream"].map(ctx.interner.intern)
        return sema.symbols.lookupAll(fqName: name).compactMap { symbol in
            guard let signature = sema.symbols.functionSignature(for: symbol),
                  signature.receiverType == receiver else { return nil }
            return (symbol, signature)
        }
    }

    private func verify(_ ctx: CompilationContext, source: Bool, importedLinks: Set<String> = []) throws {
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let stream = try #require(ctx.symbol("java.io.ByteArrayInputStream"))
        let result = sema.types.make(.classType(ClassType(classSymbol: stream, args: [], nullability: .nonNull)))
        let rows = try factories(in: ctx)
        try #require(rows.count == 2)
        let ast = try #require(ctx.ast)
        for (name, link, parameters) in [
            ("whole", defaultLink, [TypeID]()),
            ("ranged", rangeLink, [sema.types.intType, sema.types.intType]),
            ("invalidRange", rangeLink, [sema.types.intType, sema.types.intType]),
        ] {
            let matches = rows.filter { $0.1.parameterTypes == parameters }
            try #require(matches.count == 1)
            let (declaration, signature) = matches[0]
            #expect(sema.symbols.externalLinkName(for: declaration) == link)
            #expect(signature.returnType == result)
            #expect(signature.valueParameterHasDefaultValues == Array(repeating: false, count: parameters.count))
            #expect(signature.valueParameterIsVararg == Array(repeating: false, count: parameters.count))
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }
                .map(ctx.interner.resolve) == (parameters.isEmpty ? [] : ["offset", "length"]))
            if importedLinks.contains(link) {
                #expect(sema.symbols.isImportedStdlibSymbol(declaration))
            } else if source {
                let origin = sema.symbols.symbol(declaration)?.declSite.map { ctx.sourceManager.path(of: $0.start.file) }
                #expect(origin == sourcePath && !sema.symbols.isSyntheticStubSymbol(declaration))
            } else {
                #expect(sema.symbols.isSyntheticStubSymbol(declaration))
            }
            let body = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
                guard case let .funDecl(fun) = ast.arena.decl(decl),
                      ctx.interner.resolve(fun.name) == name, case let .expr(expr, _) = fun.body else { return nil }
                return expr
            }.first)
            #expect(sema.bindings.callBinding(for: body)?.chosenCallee == declaration)
        }

        try LoweringPhase().run(ctx)
        let module = try #require(ctx.kir)
        for (name, link, arity) in [
            ("whole", defaultLink, 1), ("ranged", rangeLink, 3), ("invalidRange", rangeLink, 3),
        ] {
            let function = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
                guard case let .function(function) = entry, ctx.interner.resolve(function.name) == name else { return nil }
                return function
            }.first)
            let checked = function.body.filter {
                guard case let .call(_, callee, args, _, canThrow, thrown, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == link && args.count == arity && canThrow && thrown != nil
            }
            try #require(checked.count == 1)
            if arity == 3, case let .call(_, _, arguments, _, _, _, _, _) = checked[0] {
                func integerArgument(_ id: KIRExprID) -> Int64? {
                    if case let .intLiteral(value) = module.arena.expr(id) { return value }
                    for instruction in function.body {
                        if case let .constValue(result, .intLiteral(value)) = instruction, result == id {
                            return value
                        }
                    }
                    return nil
                }
                #expect(integerArgument(arguments[1]) == 1)
                #expect(integerArgument(arguments[2]) == (name == "invalidRange" ? 99 : 2))
            }
        }
    }

    @Test(arguments: StdlibProfile.allCases)
    func sharedNativeAndWasmSourceAndBareKeepDistinctRangeFactory(profile: StdlibProfile) throws {
        let file = try catalog(profile: profile)
        for (target, authored) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true),
            (.wasmWASI, false), (.wasmWASI, true), (.wasmJS, false), (.wasmJS, true)] {
            let path = "/virtual/bytearray-input-factory.kt"
            let ctx = CompilationContext(options: CompilerOptions(moduleName: "ByteArrayInputFactory",
                inputs: [path], outputPath: "unused.kir", emit: .kirDump, target: target,
                includeStdlib: false, allowDefaultStdlibLibrary: false, stdlibProfile: profile),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            addConsumer(to: ctx, path: path)
            if authored {
                _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
            }
            try verify(ctx, source: authored)
        }
    }

    @Test(arguments: [0, 1, 2])
    func actualCurrentAndLegacyArtifactPreserveBothFactorySignatures(authoredOverloadCount: Int) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("ByteArrayInputFactory.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "ByteArrayInputFactory",
            emit: .library, outputPath: artifact.path, includeStdlib: false, stdlibOnly: true)
        let authoredLinks: Set<String> = switch authoredOverloadCount {
        case 0: []
        case 1: [defaultLink]
        default: [defaultLink, rangeLink]
        }
        if authoredOverloadCount > 0 {
            let file = try catalog(profile: .minimal)
            let contents: Data
            if authoredOverloadCount == 1 {
                // The exact original no-argument-only source prefix is the
                // transitional artifact shape from the previous migration.
                let source = String(decoding: file.contents, as: UTF8.self)
                let boundary = try #require(source.range(of: "\n// Native retains the existing checked range contract"))
                contents = Data(source[..<boundary.lowerBound].utf8)
            } else {
                contents = file.contents
            }
            _ = producer.sourceManager.addFile(path: file.path, contents: contents, origin: .bundledStdlib)
        } else {
            _ = producer.sourceManager.addFile(path: "__bundled_native/ByteArrayInputLegacy.kt",
                contents: Data("package kotlin.io\npublic fun byteArrayLegacyMarker(): Int = 1".utf8), origin: .bundledStdlib)
        }
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        let rows = try factories(in: producer)
        try #require(rows.count == 2)
        for (symbol, _) in rows {
            let link = try #require(sema.symbols.externalLinkName(for: symbol))
            #expect(sema.symbols.isSyntheticStubSymbol(symbol) == !authoredLinks.contains(link))
        }
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(with:
            Data(contentsOf: artifact.appendingPathComponent("manifest.json"))) as? [String: Any])
        let metadata = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: artifact.appendingPathComponent(metadata)))
        let links = records.filter { $0.fqName == "kotlin.io.inputStream" && $0.receiverOwnerFQName == "kotlin.ByteArray" }
            .compactMap(\.externalLinkName)
        #expect(links.count == Set(links).count)
        #expect(authoredLinks.isSubset(of: Set(links)))
        let path = "/virtual/bytearray-artifact-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, stdlibLibraryPath: artifact.path)
        addConsumer(to: ctx, path: path)
        try verify(ctx, source: false, importedLinks: Set(links))
    }
}
