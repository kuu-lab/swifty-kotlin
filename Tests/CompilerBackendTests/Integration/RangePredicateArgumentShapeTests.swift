@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangePredicateArgumentShapeTests {
    @Test(arguments: [
        "fun bad() = (1L..3L).filter(wrong = { n: Long -> n > 1L })",
        "fun bad() = ('a'..'z').filterIndexed(wrong = { i: Int, c: Char -> i > 1 })",
        "fun predicate(n: Long): Boolean = n > 1L; fun bad() = (1L..3L).any(wrong = ::predicate)",
        "fun bad(f: (Long) -> Boolean) = (1L..3L).all(wrong = f)",
        "fun bad(fs: Array<(Long) -> Boolean>) = (1L..3L).filter(*fs)",
        "fun bad(f: (Long) -> Boolean) = (1L..3L)?.none(wrong = f)",
    ])
    func invalidPredicateLabelsAndSpreadRequireDeclarations(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func canonicalPredicateNamesAndTrailingCallsRemainValid() throws {
        let ctx = try semaContext(from: """
            fun named(): List<Long> = (1L..3L).filter(predicate = { it > 1L })
            fun indexed(): List<Char> = ('a'..'z').filterIndexed(predicate = { i, c -> i > 1 })
            fun predicate(n: Long): Boolean = n > 1L
            fun ref(): Boolean = (1L..3L).any(predicate = ::predicate)
            fun typed(f: (Long) -> Boolean): Boolean = (1L..3L).all(predicate = f)
            fun trailing(): List<Long> = (1L..3L).filter { it > 1L }
            fun safe(f: (Long) -> Boolean): Boolean? = (1L..3L)?.none(predicate = f)
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sourceAndArtifactAlternateLabelsRemainOrdinary() throws {
        let declarations = """
            package kotlin.ranges
            class LongRange { fun filter(marker: String): String = marker }
            class CharRange
            fun CharRange.filterIndexed(other: (Int, Char) -> String): String = other(0, 'a')
            """
        let calls = """
            fun member(r: LongRange): String = r.filter(marker = "ok")
            fun extensionCall(r: CharRange): String = r.filterIndexed(other = { _, _ -> "ok" })
            fun safeMember(r: LongRange?): String? = r?.filter(marker = "ok")
            fun safeExtension(r: CharRange?): String? = r?.filterIndexed(other = { _, _ -> "ok" })
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let member = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "filter"].map(ctx.interner.intern)))
            let ext = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "filterIndexed"].map(ctx.interner.intern)))
            let ast = try #require(ctx.ast)
            let names = Set(["filter", "filterIndexed"].map(ctx.interner.intern))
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
        let library = directory.appendingPathComponent("RangePredicateShapeProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangePredicateShapeProject", inputs: [input], outputPath: library.path,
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
            import kotlin.ranges.filterIndexed
            """ + "\n" + calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}
