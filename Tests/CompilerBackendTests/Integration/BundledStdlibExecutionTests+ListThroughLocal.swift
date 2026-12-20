@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testLocalClassPrimitiveVarargProperties() throws {
        try compileAndRunKotlin(
            try diffCaseSource("local_class_primitive_vararg_property.kt", file: #filePath),
            expectedOutput: [
                "true\nfalse\n0\n2\n",
                String(repeating: "1\n2\n0\n2\n", count: 4),
                "a\nb\n0\n2\n",
                String(repeating: "1.5\n2.5\n0\n2\n", count: 2),
                String(repeating: "1\n2\n0\n2\n", count: 4),
                "5\n7\ny\nnull\n9\n",
            ].joined(),
            moduleName: "KUU2144LocalClassPrimitiveVararg",
            allowDefaultStdlibLibrary: false,
            expectedStderr: "",
            requireNoCompilerDiagnostics: true
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testLocalClassSiblingScopes() throws {
        try compileAndRunKotlin(
            try diffCaseSource("local_class_sibling_scopes.kt", file: #filePath),
            expectedOutput: "a=1\ngot=5\nfirst\n10\nsecond\n20\n80\n70\n",
            moduleName: "KUU1971LocalClassSiblingScopes",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testLocalClassOrdinaryBlockScopes() throws {
        try compileAndRunKotlin(
            try repositoryFileSource(
                "Tests/CompilerBackendTests/Fixtures/basic/local_class_block_scopes/local_class_block_scopes.kt",
                file: #filePath
            ),
            expectedOutput: "30\n40\n50\n60\n90\n100\n",
            moduleName: "KUU1971LocalClassBlockScopes"
        )
    }
}
