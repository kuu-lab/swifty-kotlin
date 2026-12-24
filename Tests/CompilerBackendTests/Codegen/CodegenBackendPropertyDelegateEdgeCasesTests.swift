#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

@Suite
struct CodegenBackendPropertyDelegateEdgeCasesTests {

    @Test
    func testCodegenCompilesLazyDelegateCapturedByNestedLambda() throws {
        let source = """
        fun main() {
            val value by lazy { 42 }
            val read = { value }
            println(read())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "LazyDelegateCapturedByNestedLambda",
            expected:
                """
                42
                """ + "\n",
            allowDefaultStdlibLibrary: false
        )
    }
}
#endif
