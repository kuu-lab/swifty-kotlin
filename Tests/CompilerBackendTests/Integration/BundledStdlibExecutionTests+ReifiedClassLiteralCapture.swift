@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func reifiedClassLiteralUsesLambdaCapture() throws {
        let source = try diffCaseSource("reified_class_literal_captured_lambda.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "direct:OK2\nplain:OK2\ncross:OK2\ncross-literal:OK2\ncross-const:OK\ncaptured:hello\ncross-check-yes:yes\ncross-check-no:no\n",
            moduleName: "ReifiedClassLiteralLambda",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }

    @Test
    func reifiedClassLiteralSurvivesSuspendInlineChain() throws {
        let source = try diffCaseSource("suspend_inline_crossinline_reified_class_literal.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "OK2\nOK2\nOK2\n",
            moduleName: "ReifiedClassLiteralSuspend",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
