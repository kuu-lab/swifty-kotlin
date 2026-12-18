@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testReferenceVarargArrayHigherOrderFunctions(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            abstract class Base(val name: String)
            class S : Base("s")

            fun forEachNames(vararg items: Base) {
                items.forEach { println(it.name) }
            }

            fun forEachEmpty(vararg items: Base) {
                items.forEach { }
                println("empty-ok")
            }

            fun mapNames(vararg items: Base) {
                println(items.map { it.name })
            }

            fun filterNames(vararg items: Base) {
                items.filter { it.name == "s" }.forEach { println(it.name) }
            }

            fun main() {
                forEachNames(S(), S())
                forEachEmpty(S())
                mapNames(S(), S())
                filterNames(S(), S())
            }
            """,
            expectedOutput: """
            s
            s
            empty-ok
            [s, s]
            s
            s

            """,
            moduleName: "KUU2281ReferenceVarargArrayHOF",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func regexMatchResultsKeepTheirTypeAcrossErasure(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("regex_match_result_erased_type.kt", file: #filePath),
            expectedOutput: "true\nfalse\na\na\na\n[a, a]\na\n",
            moduleName: "RegexMatchResultType",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func reifiedClassLiteralUsesLambdaCapture(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("reified_class_literal_captured_lambda.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "direct:OK2\nplain:OK2\ncross:OK2\ncross-literal:OK2\ncross-const:OK\ncaptured:hello\ncross-check-yes:yes\ncross-check-no:no\n",
            moduleName: "ReifiedClassLiteralLambda",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }

    @Test(arguments: [false, true])
    func reifiedClassLiteralSurvivesSuspendInlineChain(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("suspend_inline_crossinline_reified_class_literal.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "OK2\nOK2\nOK2\n",
            moduleName: "ReifiedClassLiteralSuspend",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func reifiedComponentForwardingKeepsCapturedAndIntersectionTypes() throws {
        try compileAndRunKotlin(
            try diffCaseSource("reflection_reified_component_forwarding.kt", file: #filePath),
            expectedOutput: "captured:0\nintersection:0\nerased:IAE\ncaptured-nested:0\n",
            moduleName: "ReifiedComponentForwarding"
        )
    }
}
