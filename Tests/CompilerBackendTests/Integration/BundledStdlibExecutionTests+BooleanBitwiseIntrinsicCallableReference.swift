import Testing

extension BundledStdlibExecutionTests {
    @Test
    func booleanBitwiseIntrinsicCallableReference() throws {
        try compileAndRunKotlin(
            try diffCaseSource("boolean_bitwise_member_callable_reference.kt", file: #filePath),
            expectedOutput: "OK\nand\nor\nxor\nfalse\ntrue\nfalse\nfalse\ntrue\nfalse\n",
            moduleName: "KUU4092BooleanBitwiseCallableReference",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0
        )
    }
}
