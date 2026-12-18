#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendStringRemovePrefixSuffixSurroundingTests {

    @Test
    func testCodegenStringRemovePrefixSuffixSurrounding() throws {
        let source = """
        fun main() {
            // removePrefix
            println("HelloWorld".removePrefix("Hello"))
            println("HelloWorld".removePrefix("Goodbye"))
            println("prefix".removePrefix("prefix"))

            // removeSuffix
            println("HelloWorld".removeSuffix("World"))
            println("HelloWorld".removeSuffix("Earth"))
            println("suffix".removeSuffix("suffix"))

            // removeSurrounding(delimiter) — both ends must match the same delimiter
            println("***star***".removeSurrounding("***"))
            println("[bracketed]".removeSurrounding("["))
            println("ab".removeSurrounding("ab"))

            // removeSurrounding(prefix, suffix) — prefix and suffix can differ
            println("<div>content</div>".removeSurrounding("<div>", "</div>"))
            println("[item]".removeSurrounding("[", "]"))
            println("no-match".removeSurrounding("<", ">"))
        }
        """

        try assertKotlinOutput(source, moduleName: "StringRemovePrefixSuffixSurrounding", expected: "World\nHelloWorld\n\nHello\nHelloWorld\n\nstar\n[bracketed]\nab\ncontent\nitem\nno-match\n")
    }
}

@Suite
struct CodegenBackendStringReplaceOverloadsTests {

    @Test
    func testCodegenStringReplaceOverloads() throws {
        let source = """
        fun main() {
            println("hello world".replace('l', 'r'))
            println("Hello World".replace("hello", "Hi", ignoreCase = true))
            println("Hello World".replace("hello", "Hi", ignoreCase = false))
            println("Hello World".replace('h', 'J', ignoreCase = true))
            println("Hello World".replace('H', 'J', ignoreCase = false))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "StringReplaceOverloads",
            expected:
                """
                herro worrd
                Hi World
                Hello World
                Jello World
                Jello World
                """
                + "\n"
        )
    }

}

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
