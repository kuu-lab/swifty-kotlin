import Testing

extension BundledStdlibExecutionTests {
    @Test
    func qualifiedPrimitiveCallableReference() throws {
        try compileAndRunKotlin(
            try diffCaseSource("qualified_primitive_callable_reference.kt", file: #filePath),
            expectedOutput: "OK\nor\n6\nfalse\n6\n",
            moduleName: "KUU4137QualifiedPrimitiveCallableReference",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0
        )
    }
}
