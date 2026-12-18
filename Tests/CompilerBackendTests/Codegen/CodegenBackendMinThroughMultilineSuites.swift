#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendMinOfLongEdgeCasesTests {

    @Test
    func testCodegenCompilesMinOfLongEdgeCases() throws {
        let source = """
        fun main() {
            println(minOf(3L, 7L))
            println(minOf(-10L, -3L))
            println(minOf(0L, 0L))
            println(minOf(Long.MIN_VALUE, Long.MAX_VALUE))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "MinOfLongEdgeCases",
            expected: """
            3
            -10
            0
            -9223372036854775808

            """
        )
    }

    @Test
    func testCodegenMinOfLongReturnsCorrectType() throws {
        let source = """
        fun minLong(a: Long, b: Long): Long = minOf(a, b)

        fun main() {
            val result: Long = minLong(100L, 200L)
            println(result)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "MinOfLongReturnType",
            expected: "100\n"
        )
    }
}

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
