#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImplicitReceiverMemberScopeFallbackProbeTests {
    private func expectPicksTopLevel(_ source: String, callee: String = "pick", count: Int = 1) throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .call(target, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(target) else { return false }
            return ctx.interner.resolve(name) == callee
        }
        #expect(calls.count == count)
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == [callee])
            #expect(sema.bindings.implicitReceiverMemberNames[call] == nil)
        }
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
        fun S.readLiteral(): String = pick(true)
        fun S.readName(flag: Boolean): String = pick(flag)
        """, count: 3)
    }
}

@Suite
struct ImplicitItUsageLeanTests {

    @Test
    func explicitNonItNestedLambdaParameterKeepsOuterImplicitItVisible() throws {
        let diagnostics = try processDiagnostics(lambdaBody: "run { x -> it }")
        #expect(
            diagnostics.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 1,
            "Expected the outer implicit-it ambiguity, got: \(diagnostics)"
        )
    }

    @Test
    func implicitNestedLambdaShadowsOuterImplicitIt() throws {
        let diagnostics = try processDiagnostics(lambdaBody: "run { it }")
        #expect(
            diagnostics.filter { $0.code == "KSWIFTK-SEMA-0003" }.isEmpty,
            "Expected refinement without an outer implicit-it ambiguity, got: \(diagnostics)"
        )
    }

    @Test
    func explicitItNestedLambdaParameterShadowsOuterImplicitIt() throws {
        let diagnostics = try processDiagnostics(lambdaBody: "run { it -> it }")
        #expect(
            diagnostics.filter { $0.code == "KSWIFTK-SEMA-0003" }.isEmpty,
            "Expected the inner explicit `it` to shadow the outer parameter, got: \(diagnostics)"
        )
    }

    private func processDiagnostics(lambdaBody: String) throws -> [Diagnostic] {
        let source = """
        package sample
        fun run(block: (Int) -> Int): Int = block(1)
        fun process(block: (Int) -> String) = block(1)
        fun process(block: (String) -> Int) = block("a")

        val result = process {
            \(lambdaBody)
        }
        """
        var diagnostics: [Diagnostic] = []
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            diagnostics = diagnosticsForPath(path, in: ctx)
        }
        return diagnostics
    }
}
#endif
