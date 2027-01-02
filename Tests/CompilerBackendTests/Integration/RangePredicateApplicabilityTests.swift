@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangePredicateApplicabilityTests {
    @Test(arguments: [
        "fun bad(f: (String) -> Boolean): List<Long> = (1L..3L).filter(f)",
        "fun bad(f: (Long) -> String): List<Long> = (1L..3L).filter(f)",
        "fun bad(f: (Int, Char) -> String): List<Char> = ('a'..'z').filterIndexed(f)",
        "fun bad(f: (Long) -> String): Boolean = (1L..3L).any(f)",
        "fun bad(f: (Long) -> Boolean?): Boolean = (1L..3L).all(f)",
        "fun bad(f: (Long) -> Boolean): List<Char> = ('a'..'z').filterNot(f)",
    ])
    func incompatiblePredicateValuesRequireOrdinaryDiagnostics(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func compatiblePredicateShapesKeepResultTypes() throws {
        let ctx = try semaContext(from: """
            fun wide(f: (Any) -> Boolean): List<Long> = (1L..3L).filter(f)
            fun exact(f: (Long) -> Boolean): List<Long> = (1L..3L).filterNot(f)
            fun indexed(f: (Int, Char) -> Boolean): List<Char> = ('a'..'z').filterIndexed(f)
            fun any(f: (Long) -> Boolean): Boolean = (1L..3L).any(f)
            fun predicate(value: Long): Boolean = value > 1L
            fun reference(): List<Long> = (1L..3L).filter(::predicate)
            fun literal(): List<Long> = (1L..3L).filter { it > 1L }
            fun safe(f: (Long) -> Boolean): Boolean? = (1L..3L)?.any(f)
            fun bottom(): Nothing = bottom()
            fun bottomValue(): List<Long> = (1L..3L).filter(bottom())
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func ordinaryDeclaredPredicateNameMayReturnOtherTypes() throws {
        let declarations = """
            package kotlin.ranges
            class LongRange { fun filter(other: (Long) -> String): String = other(1L) }
            class CharRange
            fun CharRange.filterIndexed(other: (Int, Char) -> String): String = other(0, 'a')
            """
        let calls = """
            fun member(r: LongRange, f: (Long) -> String): String = r.filter(other = f)
            fun ext(r: CharRange, f: (Int, Char) -> String): String = r.filterIndexed(other = f)
            fun safeMember(r: LongRange?, f: (Long) -> String): String? = r?.filter(other = f)
            fun safeExt(r: CharRange?, f: (Int, Char) -> String): String? = r?.filterIndexed(other = f)
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let member = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "filter"].map(ctx.interner.intern)))
            let ext = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "filterIndexed"].map(ctx.interner.intern)))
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
        let library = directory.appendingPathComponent("RangePredicateProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangePredicateProject", inputs: [input], outputPath: library.path,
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
