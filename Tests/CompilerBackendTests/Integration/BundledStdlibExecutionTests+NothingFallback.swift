@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func resultNothingCanReturnConcreteFallback() throws {
        let source = try diffCaseSource("result_nothing_get_or_else.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "-2\nonf boom\n-4\n",
            moduleName: "ResultNothingFallback",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
