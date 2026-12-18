@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func listOfNotNullFiltersValuesWithBundledStdlib() throws {
        try compileAndRunKotlin(
            try diffCaseSource("list_of_not_null.kt", file: #filePath),
            expectedOutput: "[1, 2, 3]\n[]\n[a, b]\n[]\n[9]\n[]\n",
            moduleName: "ListOfNotNullBundledStdlib",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
