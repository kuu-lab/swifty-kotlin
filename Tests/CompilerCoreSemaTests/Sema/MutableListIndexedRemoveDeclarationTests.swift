@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct MutableListIndexedRemoveDeclarationTests {
    private func context(_ source: String) -> CompilationContext {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/collections/IndexedRemove.kt", contents: Data("""
            package kotlin.collections
            @Deprecated("Use removeAt(index) instead.", ReplaceWith("removeAt(index)"), level = DeprecationLevel.ERROR)
            public external fun <T> MutableList<T>.remove(index: Int): T
            """.utf8), origin: .bundledStdlib)
        return ctx
    }

    @Test
    func namedIndexUsesOrdinaryDeclarationForDirectAndSafeReceivers() throws {
        let ctx = context("""
            @file:Suppress("DEPRECATION_ERROR")
            fun direct(list: MutableList<Int>): Int = list.remove(index = 1)
            fun safe(list: MutableList<Int>?): Int? = list?.remove(index = 1)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertRemoveOwners(in: ctx, owner: ["kotlin", "collections", "remove"])
    }

    @Test
    func namedIndexPreservesLexicalExtensionPrecedence() throws {
        let ctx = context("""
            package probe
            fun MutableList<Int>.remove(index: Int): String = "local"
            fun direct(list: MutableList<Int>): String = list.remove(index = 1)
            fun safe(list: MutableList<Int>?): String? = list?.remove(index = 1)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertRemoveOwners(in: ctx, owner: ["probe", "remove"])
    }

    @Test(arguments: [false, true])
    func namedIndexReportsDeprecation(safe: Bool) throws {
        let receiver = safe ? "MutableList<Int>?" : "MutableList<Int>"
        let call = safe ? "list?.remove(index = 1)" : "list.remove(index = 1)"
        let ctx = context("fun invalid(list: \(receiver)) { \(call) }")
        try? runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-DEPRECATED" })
    }

    @Test(arguments: [false, true])
    func namedIndexRejectsIncompatibleArgument(safe: Bool) throws {
        let receiver = safe ? "MutableList<Int>?" : "MutableList<Int>"
        let call = safe ? "list?.remove(index = \"bad\")" : "list.remove(index = \"bad\")"
        let ctx = context("""
            @file:Suppress("DEPRECATION_ERROR")
            fun invalid(list: \(receiver)) { \(call) }
            """)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    private func assertRemoveOwners(in ctx: CompilationContext, owner: [String]) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, name, _, _, range), let .safeMemberCall(_, name, _, _, range):
                return ctx.sourceManager.origin(of: range.start.file) == .user
                    && ctx.interner.resolve(name) == "remove" ? ExprID(rawValue: Int32(index)) : nil
            default:
                return nil
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == owner.map(ctx.interner.intern))
        }
    }
}
