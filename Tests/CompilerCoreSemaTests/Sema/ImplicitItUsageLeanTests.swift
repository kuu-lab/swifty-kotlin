#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ImplicitItUsageLeanTests {
    @Test
    func typedBridgeFindsDirectImplicitIt() throws {
        // One `nameRef(it)` node: kind 2, flag 1, no children.
        #expect(LeanParser.implicitItUsage(words: [1, 2, 1, 0]) == true)
    }

    @Test
    func typedBridgeHonorsNestedLambdaShadowing() throws {
        func words(lambdaFlags: UInt64) -> [UInt64] {
            // Node 0 is a lambda whose body is node 1, a `nameRef(it)` leaf.
            [2, 28, lambdaFlags, 1, 1, 2, 1, 0]
        }

        #expect(LeanParser.implicitItUsage(words: words(lambdaFlags: 2)) == false)
        #expect(LeanParser.implicitItUsage(words: words(lambdaFlags: 4)) == false)
        #expect(LeanParser.implicitItUsage(words: words(lambdaFlags: 0)) == true)
    }

    @Test
    func typedBridgeTerminatesOnCyclicGraphs() throws {
        // A block whose child list contains itself and an `it` leaf.
        #expect(LeanParser.implicitItUsage(words: [2, 33, 0, 2, 0, 1, 2, 1, 0]) == true)
    }

    @Test
    func typedBridgeRejectsMalformedRows() {
        #expect(LeanParser.implicitItUsage(words: [1, 2, 1, 0, 99]) == nil)
        #expect(LeanParser.implicitItUsage(words: [1, 2, 1, 1, 0]) == nil)
        #expect(LeanParser.implicitItUsage(words: [1, 99, 0, 0]) == nil)
    }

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
