@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeForEachTypedApplicabilityTests {
    @Test(arguments: [
        "fun bad(f: (String) -> Unit) = (1L..3L).forEach(f)",
        "fun bad(f: () -> Unit) = (1L..3L).forEach(f)",
        "fun bad(f: (Long) -> Unit) = ('a'..'z').forEach(f)",
        "fun bad(f: (Long) -> String) = (1L..3L).forEach(f)",
        "fun bad(f: (Char) -> String) = ('a'..'z').forEach(f)",
    ])
    func incompatibleTypedValuesRequireOrdinaryDiagnostics(source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func compatibleTypedValuesAndContextualUnitCoercionRemainSupported() throws {
        let ctx = try semaContext(from: """
            fun exact(f: (Long) -> Unit) = (1L..3L).forEach(f)
            fun wide(f: (Any) -> Unit) = (1L..3L).forEach(f)
            fun chars(f: (Char) -> Unit) = ('a'..'z').forEach(f)
            fun literal() = (1L..3L).forEach { it.toString() }
            fun render(value: Long): String = value.toString()
            fun reference() = (1L..3L).forEach(::render)
            fun bottom(): Nothing = bottom()
            fun bottomValue() = (1L..3L).forEach(bottom())
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func ordinaryDeclaredForEachMayAcceptAnotherReturnType() throws {
        let declarations = """
            package kotlin.ranges
            class LongRange { fun forEach(other: (Long) -> String): String = other(1L) }
            class CharRange
            fun CharRange.forEach(other: (Char) -> String): String = other('a')
            """
        let calls = """
            fun member(r: LongRange, f: (Long) -> String): String = r.forEach(other = f)
            fun ext(r: CharRange, f: (Char) -> String): String = r.forEach(other = f)
            fun safeMember(r: LongRange?, f: (Long) -> String): String? = r?.forEach(other = f)
            fun safeExt(r: CharRange?, f: (Char) -> String): String? = r?.forEach(other = f)
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let member = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "forEach"].map(ctx.interner.intern)))
            let ext = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "forEach"].map(ctx.interner.intern)))
            let name = ctx.interner.intern("forEach")
            let selected = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
                switch ast.arena.exprs[index] {
                case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                    guard callee == name else { return nil }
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
        let library = directory.appendingPathComponent("RangeForEachProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeForEachProject", inputs: [input], outputPath: library.path,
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
            import kotlin.ranges.forEach
            """ + "\n" + calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}
