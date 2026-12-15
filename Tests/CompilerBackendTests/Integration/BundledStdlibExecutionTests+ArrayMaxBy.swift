@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testArrayMaxByExecution() throws {
        try compileAndRunKotlin(
            try diffCaseSource("array_max_by.kt", file: #filePath),
            expectedOutput: try diffCaseSource("array_max_by.expected", file: #filePath),
            moduleName: "KUU2045ArrayMaxBy",
            allowDefaultStdlibLibrary: false,
            expectedStderr: ""
        )
    }
}
