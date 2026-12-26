@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct PrimitiveArrayExtensionLexicalPrecedenceTests {
    private func context(_ user: String) -> CompilationContext {
        let ctx = makeContextFromSource(user, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/collections/PrimitiveArrayHOF.kt", contents: Data("""
            package kotlin.collections
            public external fun <R> IntArray.flatMap(transform: (Int) -> Iterable<R>): List<R>
            public external fun IntArray.maxOf(selector: (Int) -> Int): Int
            """.utf8), origin: .bundledStdlib)
        return ctx
    }

    @Test
    func applicableLexicalPrimitiveArrayExtensionsWinForDirectAndSafeCalls() throws {
        let ctx = context("""
            package probe
            fun IntArray.flatMap(transform: (Int) -> List<Int>): String = "local"
            fun IntArray.maxOf(selector: (Int) -> Int): String = "local"
            fun flat(a: IntArray, f: (Int) -> List<Int>): String = a.flatMap(f)
            fun max(a: IntArray, f: (Int) -> Int): String = a.maxOf(f)
            fun flatSafe(a: IntArray?, f: (Int) -> List<Int>): String? = a?.flatMap(f)
            fun maxSafe(a: IntArray?, f: (Int) -> Int): String? = a?.maxOf(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["probe"], count: 4)
    }

    @Test
    func inapplicableLexicalExtensionsFallThroughToBundledDeclarations() throws {
        let ctx = context("""
            package probe
            fun IntArray.flatMap(transform: (String) -> List<Int>): String = "local"
            fun IntArray.maxOf(selector: (String) -> Int): String = "local"
            fun flat(a: IntArray, f: (Int) -> List<Int>): List<Int> = a.flatMap(f)
            fun max(a: IntArray, f: (Int) -> Int): Int = a.maxOf(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["kotlin", "collections"], count: 2)
    }

    @Test
    func declaredPrimitiveArrayFunctionsRemainAvailableForDirectAndSafeCalls() throws {
        let ctx = context("""
            fun flat(a: IntArray, f: (Int) -> List<Int>): List<Int> = a.flatMap(f)
            fun max(a: IntArray, f: (Int) -> Int): Int = a.maxOf(f)
            fun flatSafe(a: IntArray?, f: (Int) -> List<Int>): List<Int>? = a?.flatMap(f)
            fun maxSafe(a: IntArray?, f: (Int) -> Int): Int? = a?.maxOf(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["kotlin", "collections"], count: 4)
    }

    @Test
    func incompatibleCallbackTypesStillFail() throws {
        let ctx = context("""
            fun flat(a: IntArray, f: (String) -> List<Int>) = a.flatMap(f)
            fun max(a: IntArray, f: (String) -> Int) = a.maxOf(f)
            """)
        try? runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0473" }.count == 2)
    }

    private func assertOwners(_ ctx: CompilationContext, package: [String], count: Int) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var owners: [[String]] = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            let name: InternedString
            let range: SourceRange
            switch expression {
            case let .memberCall(_, callee, _, _, site), let .safeMemberCall(_, callee, _, _, site):
                (name, range) = (callee, site)
            default:
                continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["flatMap", "maxOf"].contains(ctx.interner.resolve(name))
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            owners.append(Array(selected.fqName.dropLast()).map(ctx.interner.resolve))
        }
        #expect(owners.count == count)
        #expect(owners.allSatisfy { $0 == package })
    }
}
