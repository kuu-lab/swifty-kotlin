@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testListSumOnNonIntElementTypesExecutesThroughBundledKotlin() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                println(listOf(1u, 2u, 3u).sum())
                println(listOf(1uL, 2uL, 3uL).sum())
                println(listOf(1L, 2L, 3L).sum())
                println(listOf(1.0, 2.0).sum())

                val emptyUInt: List<UInt> = listOf()
                println(emptyUInt.sum())

                val uintOverflow: List<UInt> = listOf(UInt.MAX_VALUE, 1u)
                println(uintOverflow.sum())
            }
            """,
            expectedOutput: """
            6
            6
            6
            3.0
            0
            0

            """
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testListSumOfWithUnsignedSelectorExecutesThroughBundledKotlin() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val values = listOf(1, 2, 3)
                println(values.sumOf { it.toUInt() })
                println(values.sumOf { it.toULong() })
                println(emptyList<Int>().sumOf { it.toUInt() })
                println(listOf("a").sumOf { UInt.MAX_VALUE })
            }
            """,
            expectedOutput: """
            6
            6
            0
            4294967295

            """
        )
    }
}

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
