import Testing

extension BundledStdlibExecutionTests {

    @Test
    func contextualCallableReferencesCompareCapturedContextValues() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3309_contextual_callable_reference_equality.kt", file: #filePath),
            expectedOutput: "true\ntrue\nfalse\nA1\ntrue\ntrue\nfalse\nA1\n",
            moduleName: "KUU3309ContextualCallableReferenceEquality",
            allowDefaultStdlibLibrary: true
        )
    }
}
