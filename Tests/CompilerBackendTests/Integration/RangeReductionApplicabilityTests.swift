@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeReductionApplicabilityTests {
    @Test(arguments: [
        "fun bad(f: (String, Long) -> String): Long = (1L..3L).reduce(f)",
        "fun bad(f: (Long, String) -> Long): Long = (1L..3L).reduce(f)",
        "fun bad(f: (Int, Char) -> Char): Char = ('a'..'z').reduceIndexed(f)",
        "fun bad(f: (Long, Long) -> String): Long = (1L..3L).reduce(f)",
        "fun bad(f: ((Long, Long) -> Long)?): Long = (1L..3L).reduce(f)",
    ])
    func incompatibleReductionOperationsRequireDeclarations(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func exactAndWidenableOperationsKeepExistingResultContracts() throws {
        let ctx = try semaContext(from: """
            fun exact(f: (Long, Long) -> Long): Long = (1L..3L).reduce(f)
            fun wide(f: (Any, Long) -> Any): Any = (1L..3L).reduce(f)
            fun otherResult(f: (Any, Long) -> String): Any = (1L..3L).reduce(f)
            fun nullableResult(f: (Any?, Long) -> String?): Any? = (1L..3L).reduce(f)
            fun indexed(f: (Int, Char, Char) -> Char): Char = ('a'..'z').reduceIndexed(f)
            fun receiver(f: Long.(Long) -> Long): Long = (1L..3L).reduce(f)
            fun indexedReceiver(f: Int.(Char, Char) -> Char): Char = ('a'..'z').reduceIndexed(f)
            fun operation(a: Long, b: Long): Long = a + b
            fun reference(): Long = (1L..3L).reduce(::operation)
            fun literal(): Long = (1L..3L).reduce { a, b -> a + b }
            fun safe(f: (Long, Long) -> Long): Long? = (1L..3L)?.reduce(f)
            fun bottom(): Nothing = bottom()
            fun bottomValue(): Long = (1L..3L).reduce(bottom())
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sourceAndArtifactAlternateLabelsRemainOrdinary() throws {
        let declarations = """
            package kotlin.ranges
            class LongRange { fun reduce(marker: String): String = marker }
            class CharRange
            fun CharRange.reduceIndexed(other: (Int, Char, Char) -> String): String = other(0, 'a', 'b')
            """
        let calls = """
            fun member(r: LongRange): String = r.reduce(marker = "ok")
            fun extensionCall(r: CharRange): String = r.reduceIndexed(other = { _, _, _ -> "ok" })
            fun safeMember(r: LongRange?): String? = r?.reduce(marker = "ok")
            fun safeExtension(r: CharRange?): String? = r?.reduceIndexed(other = { _, _, _ -> "ok" })
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let member = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "reduce"].map(ctx.interner.intern)))
            let ext = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "reduceIndexed"].map(ctx.interner.intern)))
            let ast = try #require(ctx.ast)
            let names = Set(["reduce", "reduceIndexed"].map(ctx.interner.intern))
            let selected = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
                switch ast.arena.exprs[index] {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    guard names.contains(name) else { return nil }
                    return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                default: return nil
                }
            }
            #expect(selected.count == 4)
            #expect(selected.filter { $0 == member }.count == 2)
            #expect(selected.filter { $0 == ext }.count == 2)
            #expect(sema.symbols.isSourceBackedSymbol(member) && sema.symbols.isSourceBackedSymbol(ext))
        }
        try check(kirContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeReductionProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeReductionProject", inputs: [input], outputPath: library.path,
                emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import kotlin.ranges.LongRange
            import kotlin.ranges.CharRange
            import kotlin.ranges.reduceIndexed
            """ + "\n" + calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}
