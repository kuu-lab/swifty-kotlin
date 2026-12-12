#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImplicitReceiverMemberScopeFallbackProbeTests {
    private func expectPicksTopLevel(_ source: String, callee: String = "pick") throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: callee, in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == [callee])
        #expect(sema.bindings.implicitReceiverMemberNames[call] == nil)
    }

    @Test(arguments: ["-1", "+1"])
    func signedIntegerLiteralArgumentFallsThroughToTopLevelFunction(argument: String) throws {
        try expectPicksTopLevel("""
        interface S { fun pick(value: Boolean): String }
        fun pick(value: Int): String = "outer"
        fun S.read(): String = pick(\(argument))
        """)
    }

    @Test
    func stringTemplateArgumentFallsThroughToTopLevelFunction() throws {
        try expectPicksTopLevel("""
        interface S { fun pick(value: Boolean): String }
        fun pick(value: String): String = value
        fun S.read(n: Int): String = pick("neg: $n")
        """)
    }

    @Test
    func nameReferenceArgumentFallsThroughToTopLevelFunction() throws {
        try expectPicksTopLevel("""
        interface S { fun pick(value: Boolean): String }
        fun pick(value: Int): String = "outer"
        fun S.read(): String {
            val value = 1
            return pick(value)
        }
        """)
    }

    @Test
    func companionRetypedNameReferenceFallsThroughToTopLevelFunction() throws {
        try expectPicksTopLevel("""
        class Box { companion object }
        interface S { fun pick(value: Box): String }
        fun pick(value: Box.Companion): String = "outer"
        fun S.read(): String = pick(Box)
        """)
    }

    @Test
    func booleanBinaryArgumentFallsThroughToTopLevelFunction() throws {
        try expectPicksTopLevel("""
        interface S { fun pick(value: Int): String }
        fun pick(value: Boolean): String = "outer"
        fun S.read(n: Int): String = pick(n >= 0)
        """)
    }
}
#endif
