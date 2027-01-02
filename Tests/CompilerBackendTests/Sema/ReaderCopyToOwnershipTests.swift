@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ReaderCopyToOwnershipTests {
    private let sourcePath = "__bundled_native/ReaderCopyTo.kt"
    private let defaultLink = "__kk_reader_copyTo_default"
    private let sizedLink = "__kk_reader_copyTo"

    private func catalog(profile: StdlibProfile) throws -> (path: String, contents: Data) {
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasm.contains { $0.path == sourcePath })
        return try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first { $0.path == sourcePath })
    }

    private func addConsumer(to ctx: CompilationContext, path: String) {
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import java.io.Reader
            import java.io.Writer
            import kotlin.io.copyTo as transfer

            fun defaults(reader: Reader, writer: Writer): Long = reader.transfer(out = writer)
            fun sized(reader: Reader, writer: Writer): Long = reader.transfer(bufferSize = 2, out = writer)
            fun invalidSize(reader: Reader, writer: Writer): Long = reader.transfer(writer, 0)
            """.utf8))
    }

    private func rows(in ctx: CompilationContext) throws -> [(SymbolID, FunctionSignature)] {
        let sema = try #require(ctx.sema)
        let reader = try #require(ctx.symbol("java.io.Reader"))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: reader, args: [], nullability: .nonNull)))
        return sema.symbols.lookupAll(fqName: ["kotlin", "io", "copyTo"].map(ctx.interner.intern)).compactMap { symbol in
            guard let signature = sema.symbols.functionSignature(for: symbol), signature.receiverType == receiver else { return nil }
            return (symbol, signature)
        }
    }

    private func verify(_ ctx: CompilationContext, source: Bool, importedLinks: Set<String> = []) throws {
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let writer = try #require(ctx.symbol("java.io.Writer"))
        let writerType = sema.types.make(.classType(ClassType(classSymbol: writer, args: [], nullability: .nonNull)))
        let overloads = try rows(in: ctx)
        try #require(overloads.count == 2)
        let module = try #require(ctx.kir)
        for (name, link, parameters, size) in [
            ("defaults", defaultLink, [writerType], nil as Int64?),
            ("sized", sizedLink, [writerType, sema.types.intType], 2),
            ("invalidSize", sizedLink, [writerType, sema.types.intType], 0),
        ] {
            let matching = overloads.filter { $0.1.parameterTypes == parameters }
            try #require(matching.count == 1)
            let (symbol, signature) = matching[0]
            #expect(sema.symbols.externalLinkName(for: symbol) == link)
            #expect(signature.returnType == sema.types.longType)
            #expect(signature.valueParameterHasDefaultValues == Array(repeating: false, count: parameters.count))
            #expect(signature.valueParameterIsVararg == Array(repeating: false, count: parameters.count))
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve)
                == (parameters.count == 1 ? ["out"] : ["out", "bufferSize"]))
            if importedLinks.contains(link) {
                #expect(sema.symbols.isImportedStdlibSymbol(symbol))
            } else if source {
                #expect(sema.symbols.symbol(symbol)?.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == sourcePath)
                #expect(!sema.symbols.isSyntheticStubSymbol(symbol))
            } else {
                #expect(sema.symbols.isSyntheticStubSymbol(symbol))
            }
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let arguments = try #require(body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(_, target, args, _, canThrow, _, _, _) = instruction,
                      ctx.interner.resolve(target) == link else { return nil }
                #expect(canThrow)
                return args
            }.first)
            #expect(arguments.count == parameters.count + 1)
            if let size, let value = arguments.last {
                #expect(body.contains { instruction in
                    guard case let .constValue(result, .intLiteral(integer)) = instruction else { return false }
                    return result == value && integer == size
                })
            }
        }
    }

    @Test(arguments: StdlibProfile.allCases)
    func nativeSourceBareAndWasmPreserveBothCopyOverloads(profile: StdlibProfile) throws {
        let file = try catalog(profile: profile)
        for (target, authored) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let path = "/virtual/reader-copy.kt"
            let ctx = CompilationContext(options: CompilerOptions(moduleName: "ReaderCopyTo", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile), sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner())
            addConsumer(to: ctx, path: path)
            if authored { _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib) }
            try verify(ctx, source: authored)
        }
    }

    @Test(arguments: [0, 1, 2])
    func currentAndPartialArtifactPreserveBothCopyOverloads(authoredCount: Int) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("ReaderCopyTo.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "ReaderCopyTo", emit: .library,
            outputPath: artifact.path, includeStdlib: false, stdlibOnly: true)
        let authoredLinks: Set<String> = switch authoredCount {
        case 0: []
        case 1: [defaultLink]
        default: [defaultLink, sizedLink]
        }
        if authoredCount == 0 {
            _ = producer.sourceManager.addFile(path: "__bundled_native/ReaderCopyLegacy.kt",
                contents: Data("package kotlin.io\npublic fun readerCopyLegacyMarker(): Int = 1".utf8), origin: .bundledStdlib)
        } else {
            let file = try catalog(profile: .minimal)
            let contents: Data
            if authoredCount == 1 {
                let source = String(decoding: file.contents, as: UTF8.self)
                let boundary = try #require(source.range(of: "\n@KsSymbolName(\"__kk_reader_copyTo\")"))
                contents = Data(source[..<boundary.lowerBound].utf8)
            } else {
                contents = file.contents
            }
            _ = producer.sourceManager.addFile(path: file.path, contents: contents, origin: .bundledStdlib)
        }
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        let overloads = try rows(in: producer)
        try #require(overloads.count == 2)
        for (symbol, _) in overloads {
            let link = try #require(sema.symbols.externalLinkName(for: symbol))
            #expect(sema.symbols.isSyntheticStubSymbol(symbol) == !authoredLinks.contains(link))
        }
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(with:
            Data(contentsOf: artifact.appendingPathComponent("manifest.json"))) as? [String: Any])
        let metadata = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: artifact.appendingPathComponent(metadata)))
        let links = records.filter { $0.fqName == "kotlin.io.copyTo" && $0.receiverOwnerFQName == "java.io.Reader" }
            .compactMap(\.externalLinkName)
        #expect(links.count == Set(links).count)
        #expect(authoredLinks.isSubset(of: Set(links)))
        let path = "/virtual/reader-copy-artifact.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, stdlibLibraryPath: artifact.path)
        addConsumer(to: ctx, path: path)
        try verify(ctx, source: false, importedLinks: Set(links))
    }

    @Test(arguments: ["reader.copyTo(writer, wrong = 2)", "reader.copyTo(writer, bufferSize = 2L)"])
    func authoredCopyRejectsInvalidNameAndType(call: String) throws {
        let file = try catalog(profile: .minimal)
        let path = "/virtual/reader-copy-invalid.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import java.io.Reader
            import java.io.Writer
            import kotlin.io.copyTo
            fun invalid(reader: Reader, writer: Writer): Long = \(call)
            """.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }
}
