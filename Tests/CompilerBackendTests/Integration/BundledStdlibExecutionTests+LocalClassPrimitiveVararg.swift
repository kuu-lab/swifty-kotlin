@testable import CompilerCore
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
