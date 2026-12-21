#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendMixedIntCharCompareToTests {
    @Test
    func testComparisonUsesIntCharCompareToExtension() throws {
        let source = """
        operator fun Int.compareTo(c: Char) = 0
        fun foo(x: Int, y: Char): String {
            if (x < y) throw Error()
            return "OK"
        }
        fun main() { println(foo(42, 'O')) }
        """

        try assertKotlinOutput(
            source,
            moduleName: "MixedIntCharCompareTo",
            expected: "OK\n"
        )
    }
}

@Suite
struct CodegenBackendMultilineOperatorContinuationTests {

    @Test
    func testCodegenCompilesTopLevelDeclarationsWithTrailingOperatorContinuation() throws {
        let source = """
        val total: Int = 1 +
            (2 + 3)

        fun sum(): Int = total +
            4

        class Version(val major: Int, val minor: Int) {
            fun isAtLeast(major: Int, minor: Int): Boolean =
                this.major > major ||
                    (this.major == major && this.minor >= minor)
        }

        fun main() {
            println(total)
            println(sum())
            val v = Version(2, 1)
            println(v.isAtLeast(2, 1))
            println(v.isAtLeast(2, 2))
            println(v.isAtLeast(1, 9))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "MultilineOperatorContinuation",
            expected: "6\n10\ntrue\nfalse\ntrue\n"
        )
    }

}
#endif
