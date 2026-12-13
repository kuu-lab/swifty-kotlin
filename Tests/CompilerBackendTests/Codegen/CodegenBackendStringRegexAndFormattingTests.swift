#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendStringRegexAndFormattingTests {

    @Test
    func testCodegenStringPureKotlinRegexAndFormattingOperations() throws {
        let source = """
        fun main() {
            val r1 = "a.c".toRegex()
            println("abc".matches(r1))
            println("axc".matches(r1))
            println("123".matches(r1))
            println("xyz abc 123".contains(r1))
            println("xyz".contains(r1))

            val r2 = "hello".toRegex(RegexOption.IGNORE_CASE)
            println("HELLO".matches(r2))

            val r3 = "^test$".toRegex(setOf(RegexOption.IGNORE_CASE, RegexOption.MULTILINE))
            println("TEST".matches(r3))

            println("hello".concat(" world"))
            println("".concat("kotlin"))

            println("Hello %s %d".format("world", 42))

            val cs: CharSequence = "hello"
            println(cs.codePointCount())
            println(cs.codePointCount(2))
            println(cs.codePointCount(1, 4))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringPureKotlinRegexAndFormatting",
            expected:
                """
                true
                true
                false
                true
                false
                true
                true
                hello world
                kotlin
                Hello world 42
                5
                3
                3
                """
                + "\n"
        )
    }

    @Test
    func testBuiltinConstructorRuntimeCalleeSelectionsExecute() throws {
        let source = """
        fun Regex(seed: Int): String = "user:$seed"

        fun main() {
            println(IntArray(2).size)
            println(Regex("a").matches("a"))
            println(Regex("a", RegexOption.IGNORE_CASE).matches("A"))
            println(Regex("a", setOf(RegexOption.IGNORE_CASE)).matches("A"))

            val sequence: CharSequence = "sequence"
            println(StringBuilder("string").append("!").toString())
            println(StringBuilder(sequence).append("!").toString())
            println(StringBuilder(2).append("capacity").toString())
            println(Regex(7))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "BuiltinConstructorRuntimeCalleeSelections",
            expected:
                """
                2
                true
                true
                true
                string!
                sequence!
                capacity
                user:7
                """
                + "\n"
        )
    }
}
#endif
