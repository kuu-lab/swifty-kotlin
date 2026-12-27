#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kotlinStringDoesNotExposeJavaStaticMembers() throws {
        try withWorkspace { root in
            try assertJVMDiagnosticsInWorkspace("fun main() { String.valueOf(5) }", root: root, messageContains: "valueOf", mode: .jvmClass)

            let instanceResult = try compile("fun main() { String(\"text\").getChars(0, 1, CharArray(1), 0) }", root: root, mode: .jvmClass)
            #expect(instanceResult.0 != 0)
        }
    }

    @Test
    func javaLangStringRemainsDistinctFromKotlinString() throws {
        try withWorkspace { root in
            let result = try compile("fun accept(value: java.lang.String) {}; fun main() { accept(\"text\") }", root: root, mode: .jvmClass)
            #expect(result.0 != 0)
        }
    }

    @Test
    func kotlinStringEmptyConstructorIsAvailableToBothCompilers() throws {
        try withWorkspace { root in
            let source = """
            fun main() {
                val s = String()
                println(s.length)
                println(s.isEmpty())
                println(s == "")
            }
            """
            let official = try m11Runtime()
            let own = try ownStdlibLibrary().path
            try source.write(to: root.appendingPathComponent("hello.kt"), atomically: true, encoding: .utf8)
            let reference = try jvmTool("kotlinc", ["hello.kt", "-cp", official, "-d", "reference.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let expected = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + official, "HelloKt"])
            try #require(expected.exitCode == 0, "\(expected.stderr)")
            #expect(expected.stderr.isEmpty)

            let external = try jvmTool("kotlinc", ["hello.kt", "-no-stdlib", "-no-reflect", "-classpath", own, "-d", "external.jar"], root: root)
            try #require(external.exitCode == 0, "\(external.stderr)")
            let (candidate, exit, diagnostics) = try m22Build(
                root: root, sources: [("hello.kt", source)], name: "classes", mode: .jvmClass, classpath: [own]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            for artifact in [root.appendingPathComponent("external.jar"), candidate] {
                let result = try java(["-cp", artifact.path + ":" + own, "HelloKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected.stdout)
                #expect(result.stderr.isEmpty)
            }
        }
    }

    @Test
    func textLengthUsesDeclaredReceiverAndKeepsUserProperties() throws {
        let source = """
        private class Box(val value: Int)
        private val Box.length: Int get() = value + 10

        private fun stringLength(value: String): Int = value.length
        private fun sequenceLength(value: CharSequence): Int = value.length

        fun main() {
            println(stringLength(""))
            println(stringLength("a😀"))
            println(sequenceLength("a😀"))
            println(sequenceLength(StringBuilder("four")))
            println(Box(7).length)
        }
        """
        try withWorkspace { root in
            try runRuntimeParity(source, expected: "0\n3\n3\n4\n17\n", mode: .jvmClass, root: root)
        }
    }
}
#endif
