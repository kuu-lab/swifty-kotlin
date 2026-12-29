@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct WriterBufferedTypedOwnershipTests {
    enum Mode: String, CaseIterable, Sendable {
        case bare, stockSource, partialSource, stockArtifact, partialArtifact, legacyArtifact

        var importsArtifact: Bool {
            self == .stockArtifact || self == .partialArtifact || self == .legacyArtifact
        }
        var authored: Bool { self != .bare && self != .legacyArtifact }
        var partial: Bool { self == .partialSource || self == .partialArtifact }
    }

    private func addCatalog(to ctx: CompilationContext, mode: Mode) throws {
        guard mode.authored else { return }
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let library = try #require(sources.first { $0.path == "__bundled_native/WriterBuffering.kt" })
        var source = try #require(String(data: library.contents, encoding: .utf8))
        if mode.partial {
            let sized = """
                @KsSymbolName("__kk_writer_buffered")
                public external fun Writer.buffered(bufferSize: Int): BufferedWriter
                """
            try #require(source.components(separatedBy: sized).count == 2)
            source = source.replacingOccurrences(of: sized, with: """
                public fun Writer.buffered(bufferSize: Long): BufferedWriter = this.buffered()
                """)
        }
        _ = ctx.sourceManager.addFile(path: library.path, contents: Data(source.utf8), origin: .bundledStdlib)
    }

    @Test(arguments: Mode.allCases)
    func exactFactoryShapesKeepMissingIntAndDistinctLong(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("WriterBuffering.kklib")
        let defaultLink = "__kk_writer_buffered_default"
        let intLink = "__kk_writer_buffered"
        var exportedLinks: Set<String> = []
        if mode.importsArtifact {
            let producer = makeCompilationContext(inputs: [], moduleName: "WriterBuffering",
                emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
            try addCatalog(to: producer, mode: mode)
            if !mode.authored {
                _ = producer.sourceManager.addFile(path: "__bundled_native/WriterLegacyMarker.kt",
                    contents: Data("package kotlin.io\npublic fun writerLegacyMarker(): Int = 1".utf8),
                    origin: .bundledStdlib)
            }
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            let sema = try #require(producer.sema)
            let name = ["kotlin", "io", "buffered"].map(producer.interner.intern)
            for (link, bootstrap) in [(defaultLink, !mode.authored), (intLink, !mode.authored || mode.partial)] {
                let matches = sema.symbols.lookupAll(fqName: name).filter {
                    sema.symbols.externalLinkName(for: $0) == link
                }
                try #require(matches.count == 1, "\(mode) producer \(link)")
                #expect(sema.symbols.isSyntheticStubSymbol(matches[0]) == bootstrap)
            }
            try CodegenPhase().run(producer)
            let manifest = try #require(JSONSerialization.jsonObject(with:
                Data(contentsOf: library.appendingPathComponent("manifest.json"))) as? [String: Any])
            let metadata = try #require(manifest["metadata"] as? String)
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadata)))
            let linked = records.filter { $0.fqName == "kotlin.io.buffered" && $0.receiverOwnerFQName == "java.io.Writer" }
                .compactMap(\.externalLinkName)
            #expect(linked.count == Set(linked).count)
            exportedLinks = Set(linked)
            if mode.authored { #expect(exportedLinks.contains(defaultLink)) }
            if mode.authored && !mode.partial { #expect(exportedLinks.contains(intLink)) }
        }
        let path = "/virtual/writer-buffered-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: mode.importsArtifact ? library.path : nil)
        var consumer = """
            import java.io.Writer
            import java.io.BufferedWriter
            import kotlin.io.buffered as factory

            fun defaults(writer: Writer): BufferedWriter = writer.factory()
            fun sized(writer: Writer, size: Int): BufferedWriter = writer.factory(bufferSize = size)
            """
        if mode.partial {
            consumer += """

                fun wide(writer: Writer, size: Long): BufferedWriter = writer.factory(bufferSize = size)
                """
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(consumer.utf8))
        if !mode.importsArtifact { try addCatalog(to: ctx, mode: mode) }
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let name = ["kotlin", "io", "buffered"].map(ctx.interner.intern)
        let writer = try #require(ctx.symbol("java.io.Writer"))
        let buffered = try #require(ctx.symbol("java.io.BufferedWriter"))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: writer, args: [], nullability: .nonNull)))
        let result = sema.types.make(.classType(ClassType(classSymbol: buffered, args: [], nullability: .nonNull)))
        let candidates = sema.symbols.lookupAll(fqName: name).filter {
            sema.symbols.functionSignature(for: $0)?.receiverType == receiver
        }
        #expect(candidates.count == (mode.partial ? 3 : 2))
        let ast = try #require(ctx.ast)
        for (function, parameterTypes, link, authored) in [
            ("defaults", [TypeID](), defaultLink, mode.authored),
            ("sized", [sema.types.intType], intLink, mode.authored && !mode.partial),
        ] {
            let matches = candidates.filter {
                sema.symbols.externalLinkName(for: $0) == link
            }
            try #require(matches.count == 1, "\(mode) consumer \(link)")
            let declaration = matches[0]
            let signature = try #require(sema.symbols.functionSignature(for: declaration))
            #expect(signature.parameterTypes == parameterTypes)
            #expect(signature.returnType == result)
            #expect(signature.valueParameterHasDefaultValues == Array(repeating: false, count: parameterTypes.count))
            #expect(signature.valueParameterIsVararg == Array(repeating: false, count: parameterTypes.count))
            if mode.importsArtifact && exportedLinks.contains(link) {
                #expect(sema.symbols.isImportedStdlibSymbol(declaration))
            } else {
                #expect(sema.symbols.isSyntheticStubSymbol(declaration) == !authored)
            }
            let body = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
                guard case let .funDecl(functionDecl) = ast.arena.decl(decl),
                      ctx.interner.resolve(functionDecl.name) == function,
                      case let .expr(expr, _) = functionDecl.body else { return nil }
                return expr
            }.first)
            #expect(sema.bindings.callBinding(for: body)?.chosenCallee == declaration)
        }
        if mode.partial {
            let wide = try #require(candidates.first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.longType]
            })
            #expect(sema.symbols.externalLinkName(for: wide) != intLink)
            #expect(!sema.symbols.isSyntheticStubSymbol(wide))
            let expression = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
                guard case let .funDecl(function) = ast.arena.decl(decl),
                      ctx.interner.resolve(function.name) == "wide",
                      case let .expr(expr, _) = function.body else { return nil }
                return expr
            }.first)
            #expect(sema.bindings.callBinding(for: expression)?.chosenCallee == wide)
        }
    }

    @Test func samePackageUserFunctionIsNotConvertedIntoRuntimeFallback() throws {
        let path = "/virtual/WriterBuffering.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let userFile = ctx.sourceManager.addFile(path: path, contents: Data("""
            package kotlin.io

            import java.io.Writer
            import java.io.BufferedWriter

            public fun Writer.buffered(bufferSize: Int): BufferedWriter = this as BufferedWriter
            """.utf8))
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let name = ["kotlin", "io", "buffered"].map(ctx.interner.intern)
        let sized = sema.symbols.lookupAll(fqName: name).filter {
            sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.intType]
        }
        let authored = try #require(sized.first {
            sema.symbols.symbol($0)?.declSite?.start.file == userFile
        })
        #expect(!sema.symbols.isSyntheticStubSymbol(authored))
        #expect(sema.symbols.externalLinkName(for: authored) == nil)
        let runtime = try #require(sized.first {
            sema.symbols.externalLinkName(for: $0) == "__kk_writer_buffered"
        })
        #expect(runtime != authored)
    }

}
