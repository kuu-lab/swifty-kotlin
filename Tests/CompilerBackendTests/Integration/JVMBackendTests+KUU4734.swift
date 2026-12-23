#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu4734TextReferenceReflectiveCallUsesRealSignature() throws {
        // The official runtime rejects reflective calls into stdlib multifile facades,
        // even for kotlinc output (IllegalCallableAccessException).
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            class Odd : CharSequence {
                override val length: Int get() = 1
                override fun get(index: Int): Char = 'c'
                override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = "c"
                override fun toString(): String = "T"
            }

            fun main() {
                val indent = String::trimIndent
                println(indent.call("  a"))
                val repeat = String::repeat
                println(repeat.call("ab", 2))
                val lines = String::lines
                println(lines.call("a\\nb"))
                val withText: (String, (Char) -> CharSequence) -> String = String::replaceFirstChar
                println((withText as kotlin.reflect.KFunction<*>).call("abc", { _: Char -> Odd() }))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], classpath: [library.path], mainClass: "HelloKt", expected: "a\nabab\n[a, b]\nTbc\n", expectEmptyStderr: true)
        }
    }

    @Test
    func kuu4734SuspendConvertedTextReference() throws {
        try runRuntimeParity("""
        suspend fun main() {
            val trim: suspend (String) -> String = String::trimIndent
            println(trim("  a"))
            val take: suspend (String, Int) -> String = String::take
            println(take("hello", 2))
        }
        """, expected: "a\nhe\n", mode: .jvmClass)
        
    }

}
#endif
