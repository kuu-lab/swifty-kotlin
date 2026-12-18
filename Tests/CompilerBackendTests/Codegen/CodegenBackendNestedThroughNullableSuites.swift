#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendNestedEscapingFunctionTypesTests {
    @Test
    func codegenNestedEscapingFunctionTypeBooleanComparison() throws {
        let source = KotlinSourceFixtures.nestedEscapingFunctionTypeBooleanComparison

        try assertKotlinOutput(
            source,
            moduleName: "NestedEscapingFunctionTypes",
            expected:
                """
                false
                false
                """
                + "\n"
        )
    }

}

@Suite
struct CodegenBackendNoWhenBranchMatchedExceptionTests {

    @Test(arguments: [true, false])
    func testCodegenNoWhenBranchMatchedExceptionMessages(allowDefaultStdlibLibrary: Bool) throws {
        let source = try diffCaseSource("kuu1326_no_when_branch_matched_exception.kt")

        try assertKotlinOutput(
            source,
            moduleName: "NoWhenBranchMatchedExceptionMessages",
            expected: "null\nnull\nmissing\nnull\ntrue\nexplicit\ntrue\njava.lang.RuntimeException: cause\ntrue\nnull\ntrue\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test
    func testCodegenCatchesNoWhenBranchMatchedException() throws {
        let source = """
        fun main() {
            try {
                throw NoWhenBranchMatchedException("missing")
            } catch (e: NoWhenBranchMatchedException) {
                println("no-when")
            }

            try {
                throw NoWhenBranchMatchedException()
            } catch (e: RuntimeException) {
                println("runtime")
            }
        }
        """

        try assertKotlinOutput(source, moduleName: "NoWhenBranchMatchedExceptionCase", expected: "no-when\nruntime\n")
    }
}

@Suite
struct CodegenBackendNullableGenericDefaultElvisTests {
    @Test
    func nullableGenericDefaultArgumentElvisReturnsFallback() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let source = """
        fun <T : Any?> someFunc(a: T, arg: T? = null): T = arg ?: a

        fun box(): String {
            var key: String? = null
            key = someFunc("a")
            if (key != "a") return "FAIL1"
            key = someFunc("a", "b")
            if (key != "b") return "FAIL2"

            var key1: Int? = null
            key1 = someFunc(42)
            if (key1 != 42) return "FAIL3"
            key1 = someFunc(42, 24)
            if (key1 != 24) return "FAIL3"
            return "OK"
        }

        fun main() {
            println(box())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "NullableGenericDefaultArgumentElvis",
            expected: "OK\n",
            optLevel: optLevel
        )
    }
}
#endif
