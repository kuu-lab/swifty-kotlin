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
        try assertRemoveOwners(in: ctx, owner: ["kotlin", "collections", "remove"], result: \.intType)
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
        try assertRemoveOwners(in: ctx, owner: ["probe", "remove"], result: \.stringType)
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
        try assertNoRemoveBinding(in: ctx)
    }

    @Test(arguments: [false, true])
    func invalidLabelCannotSelectTheIndexedExtension(safe: Bool) throws {
        let receiver = safe ? "MutableList<Int>?" : "MutableList<Int>"
        let call = safe ? "list?.remove(position = 1)" : "list.remove(position = 1)"
        let ctx = context("""
            @file:Suppress("DEPRECATION_ERROR")
            fun invalid(list: \(receiver)) { \(call) }
            """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        try assertNoRemoveBinding(in: ctx)
    }

    private func assertNoRemoveBinding(in ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let calls = try removeCalls(in: ctx)
        try #require(calls.count == 1)
        let call = try #require(calls.first)
        #expect(sema.bindings.callBinding(for: call) == nil)
        #expect(sema.bindings.callableTarget(for: call) == nil)
    }

    @Test
    func positionalAndNamedElementCallsKeepTheMemberResult() throws {
        let ctx = context("""
            fun positional(list: MutableList<Int>): Boolean = list.remove(1)
            fun named(list: MutableList<Int>): Boolean = list.remove(element = 1)
            fun safe(list: MutableList<Int>?): Boolean? = list?.remove(element = 1)
            """)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let calls = try removeCalls(in: ctx)
        try #require(calls.count == 3)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            let name = callee.fqName.map(ctx.interner.resolve).joined(separator: ".")
            let range = try #require(ctx.ast?.arena.exprRange(call))
            #expect(signature.returnType == sema.types.booleanType, "\(ctx.sourceManager.slice(range)) resolved to \(name)")
            #expect(binding.parameterMapping == [0: 0])
        }
    }

    private func removeCalls(in ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, name, _, _, range), let .safeMemberCall(_, name, _, _, range):
                return ctx.sourceManager.origin(of: range.start.file) == .user
                    && ctx.interner.resolve(name) == "remove" ? ExprID(rawValue: Int32(index)) : nil
            default:
                return nil
            }
        }
    }

    private func assertRemoveOwners(
        in ctx: CompilationContext, owner: [String], result: KeyPath<TypeSystem, TypeID>
    ) throws {
        let calls = try removeCalls(in: ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == owner.map(ctx.interner.intern))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            let expected = sema.types[keyPath: result]
            if case .safeMemberCall = ast.arena.expr(call) {
                #expect(sema.bindings.exprType(for: call) == sema.types.makeNullable(expected))
            } else {
                #expect(sema.bindings.exprType(for: call) == expected)
            }
        }
    }
}
