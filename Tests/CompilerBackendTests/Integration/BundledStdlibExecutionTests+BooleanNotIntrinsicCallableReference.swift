import Testing

extension BundledStdlibExecutionTests {
    @Test
    func booleanNotIntrinsicCallableReference() throws {
        try compileAndRunKotlin(
            try diffCaseSource("boolean_not_callable_reference.kt", file: #filePath),
            expectedOutput: "OK\nfalse\ntrue\nfalse\nfalse\n",
            moduleName: "KUU2341BooleanNotCallableReference",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0
        )
    }
}
