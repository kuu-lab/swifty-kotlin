#if canImport(Testing)
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
