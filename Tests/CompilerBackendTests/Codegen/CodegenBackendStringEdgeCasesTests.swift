#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendStringEdgeCasesTests {

    @Test
    func testCodegenCompilesStringEdgeCases() throws {
        let source = """
        fun dumpLines(prefix: String, values: List<String>) {
            println("$prefix:${values.joinToString("|")}")
        }

        fun main() {
            println("hello".substringBefore("."))
            println("hello.world.kt".substringBefore("."))
            println("hello.world.kt".substringBeforeLast("."))
            println("nodelem".substringBefore(":"))

            println("hello".replaceFirstChar { 'H' })
            println("beta".replaceFirstChar { 'B' })
            println("".replaceFirstChar { 'X' })

            dumpLines("lines-empty", "".lines())
            dumpLines("lines-ascii", "a\nb\n".lines())
            dumpLines("lines-unicode", "こんにちは\n世界".lines())

            dumpLines("seq-empty", "".lineSequence().toList())
            dumpLines("seq-mixed", "a\r\nb\nc".lineSequence().toList())
            dumpLines("seq-head-tail", "\nalpha\n".lineSequence().toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "StringEdgeCases",
            expected:
                """
                hello
                hello
                hello.world
                nodelem
                Hello
                Beta

                lines-empty:
                lines-ascii:a|b|
                lines-unicode:こんにちは|世界
                seq-empty:
                seq-mixed:a|b|c
                seq-head-tail:|alpha|
                """
                + "\n"
        )
    }
}
#endif
