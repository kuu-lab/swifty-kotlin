import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testSuspendSAMFunctionValueAdaptation() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_2434_suspend_sam_function_values.kt", file: #filePath),
            expectedOutput: "OK\nOK\n",
            moduleName: "KUU2434SuspendSAMAdaptation",
            allowDefaultStdlibLibrary: false
        )
    }
}
