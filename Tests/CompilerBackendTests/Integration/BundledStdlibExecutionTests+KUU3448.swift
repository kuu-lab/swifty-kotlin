import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testKUU3448ArrayHOFCompleteness() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3448_array_hof.kt", file: #filePath),
            expectedOutput: "KUU-3448 array HOFs passed\n",
            moduleName: "KUU3448ArrayHOFCompleteness",
            allowDefaultStdlibLibrary: false
        )
    }
}
