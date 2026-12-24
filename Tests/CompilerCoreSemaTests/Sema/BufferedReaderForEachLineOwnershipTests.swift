@testable import CompilerCore
import Foundation
import Testing

@Suite
struct BufferedReaderForEachLineOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func normalResolutionSelectsOneDeclarationAndRetainsTheThrowingBridge(profile: StdlibProfile) throws {
        let ownerPath = "__bundled_java/io/BufferedReader.kt"
        let bundledPaths = Set([ownerPath, "__bundled_kotlin/internal/Annotations.kt"])
        let bundled = try BundledStdlib.collectBundledStdlibSources(profile: profile)
            .filter { bundledPaths.contains($0.path) }
        #expect(Set(bundled.map(\.path)) == bundledPaths)

        for (target, inputs) in [
            (TargetTriple.hostDefault(), []), (.hostDefault(), bundled),
            (.wasmWASI, []), (.wasmWASI, bundled),
        ] {
            let path = "reader-lines.kt"
            let sources = SourceManager()
            _ = sources.addFile(path: path, contents: Data("""
            import java.io.BufferedReader

            fun visit(reader: BufferedReader?, action: (String) -> Unit): Unit? =
                reader?.forEachLine(action = action)
            """.utf8))
            for input in inputs {
                _ = sources.addFile(path: input.path, contents: input.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "BufferedReaderForEachLineOwnership", inputs: [path], outputPath: "unused.kir",
                emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try LoadSourcesPhase().run(ctx)
            try LexPhase().run(ctx)
            try ParsePhase().run(ctx)
            try BuildASTPhase().run(ctx)
            try SemaPhase().run(ctx)
            try #require(!ctx.diagnostics.hasError)
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .safeMemberCall(_, name, _, _, range)? = ast.arena.expr(id),
                      ctx.sourceManager.path(of: range.start.file) == path,
                      ctx.interner.resolve(name) == "forEachLine"
                else { return nil }
                return id
            }
            try #require(calls.count == 1)
            let binding = try #require(sema.bindings.callBinding(for: calls[0]))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["java", "io", "BufferedReader", "forEachLine"])
            #expect(symbol.declSite.map { sources.path(of: $0.start.file) } == (inputs.isEmpty ? nil : ownerPath))
            #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == "__kk_buffered_reader_forEachLine")
            #expect(sema.symbols.lookupAll(fqName: symbol.fqName).count == 1)
        }
    }
}
