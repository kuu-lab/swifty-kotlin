#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendStringSliceTests {

    @Test
    func testCodegenStringSliceUsesRangeAndIterableRuntimeHelpers() throws {
        let source = """
        fun main() {
            val s = "hello world"
            println(s.slice(0..4))
            println(s.slice(6..10))
            println(s.slice(0 until 5))
            println(s.slice(listOf(0, 1, 4)))

            val r = 0..4
            println(s.slice(r))

            println("abcde".slice(1..3))
            println("abcde".slice(listOf(4, 2, 0)))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "StringSlice",
            expected: "hello\nworld\nhello\nheo\nhello\nbcd\neca\n"
        )
    }

    @Test
    func testCodegenStringSliceEmptyRange() throws {
        let source = """
        fun main() {
            println("hello".slice(0 until 0))
            println("hello".slice(2..1))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "StringSliceEmpty",
            expected: "\n\n"
        )
    }
}
#endif
