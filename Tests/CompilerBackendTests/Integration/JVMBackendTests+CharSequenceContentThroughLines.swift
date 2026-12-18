#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    /// KUU-4648: `CharSequence?.contentEquals` used to be unresolved on the JVM backend
    /// (KSWIFTK-SEMA-0024) because only the Native bundled stdlib declared it.
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func charSequenceContentEqualsResolvesWithNullableReceiverAndIgnoreCase(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                val nullableNull: String? = null
                val nullableA: String? = "abc"
                val nullableUpper: String? = "ABC"
                println(nullableNull.contentEquals(null))
                println(nullableNull.contentEquals(nullableA))
                println(nullableA.contentEquals(null))
                println(nullableA.contentEquals(nullableUpper))
                println(nullableA.contentEquals(nullableUpper, true))
                println(nullableA.contentEquals(nullableUpper, false))
                println(sameText(StringBuilder("abc"), "abc"))
                println(sameText(StringBuilder("abc"), "abd"))
                println("".contentEquals(null))
                println("".contentEquals(""))
                println("abc".contentEquals("abcd", true))
                println("\\uD801\\uDC00".contentEquals("\\uD801\\uDC28", true))
                println("\\uD801\\uDC00".contentEquals("\\uD801\\uDC28", false))
            }

            fun sameText(left: CharSequence, right: CharSequence?): Boolean = left contentEquals right
            """, expected: "true\nfalse\nfalse\nfalse\ntrue\nfalse\ntrue\nfalse\nfalse\ntrue\nfalse\ntrue\nfalse\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledCharSequenceEndsWithUsesDefaultAndExplicitArguments() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            fun main() {
                val suffix: CharSequence = StringBuilder(".xml")
                val filename: CharSequence = StringBuilder("vector.XML")
                println(filename.endsWith(suffix))
                println(filename.endsWith(suffix, ignoreCase = true))
                println(filename.endsWith(""))
                println("x".let { it as CharSequence }.endsWith(filename))
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "false\ntrue\ntrue\nfalse\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func charSequenceLinesMatchesPrecompiledKotlinConsumer() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            fun render(value: CharSequence): String {
                val lines = value.lines()
                return lines.size.toString() + ":" + lines.joinToString("|")
            }
            fun main() {
                println(render(StringBuilder("a\r\nb\nc\rd\n")))
                println(render(""))
                println(render("\r\n\n"))
                println("hello".lines().single())
            }
            """#
            let input = root.appendingPathComponent("Lines.kt")
            try source.write(to: input, atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", [input.path, "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let (candidate, exit, diagnostics) = try m22Build(root: root, sources: [("Lines.kt", source)],
                                                            name: "candidate.jar", classpath: [stdlib.path])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            for program in [reference, candidate] {
                let run = try java(["-cp", program.path + ":" + stdlib.path, "LinesKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == "5:a|b|c|d|\n1:\n3:||\nhello\n")
            }
        }
    }
}
#endif
