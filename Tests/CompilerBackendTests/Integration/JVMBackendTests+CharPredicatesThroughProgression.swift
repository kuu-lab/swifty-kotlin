#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charPredicatesResolveAndExecuteOnJVM() throws {
        let library = try ownStdlibLibrary()
        let source = """
        fun main() {
            println('A'.isLetter())
            println('1'.isDigit())
            println(' '.isWhitespace())
            println('7'.isLetterOrDigit())
            println('A'.isLetterOrDigit())
            println('!'.isLetterOrDigit())
        }
        """
        let expected = "true\ntrue\ntrue\ntrue\ntrue\nfalse\n"
        try withWorkspace { root in
            try runRuntimeParity(source, expected: expected, mode: .jvmJar, root: root)

            let javaSource = """
            public class JavaCharPredicateConsumer {
                public static void main(String[] args) {
                    System.out.println(kotlin.text.CharsKt.isLetter('A'));
                    System.out.println(kotlin.text.CharsKt.isLetter('7'));
                    System.out.println(kotlin.text.CharsKt.isLetterOrDigit('A'));
                    System.out.println(kotlin.text.CharsKt.isLetterOrDigit('7'));
                    System.out.println(kotlin.text.CharsKt.isLetterOrDigit('!'));
                }
            }
            """
            try javaSource.write(to: root.appendingPathComponent("JavaCharPredicateConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaCharPredicateConsumer.java"], root: root)
            let javaExecution = try java(["-cp", root.path + ":" + library.path, "JavaCharPredicateConsumer"])
            #expect(javaExecution.stdout == "true\nfalse\ntrue\ntrue\nfalse\n")
            #expect(javaExecution.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func charProgressionIteratorMatchesRuntimeABI() throws {
        let library = try ownStdlibLibrary()
        let officialRuntime = try m11Runtime()
        try withWorkspace { root in
            let source = """
            fun main() {
                val progression: CharProgression = CharRange('a', 'd')
                val iterator: kotlin.collections.CharIterator = progression.iterator()
                println(iterator.nextChar())
                println(iterator.next())
                val read = iterator::next
                println(read())
                println(read.call())
                println(Letters().read())
            }

            class Letters : kotlin.collections.CharIterator() {
                override fun hasNext(): Boolean = true
                override fun nextChar(): Char = 'x'
                fun read(): Char = super.next()
            }
            """
            let app = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar")
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let bytecode = try javap(["-c", "-cp", app.0.path, "MainKt"])
            #expect(bytecode.stdout.components(separatedBy: "CharIterator.nextChar:()C").count >= 4)
            let official = try java(["-cp", app.0.path + ":" + officialRuntime, "MainKt"])
            #expect(official.stdout == "a\nb\nc\nd\nx\n")
            #expect(official.stderr.isEmpty)
            let own = try java(["-cp", app.0.path + ":" + library.path, "MainKt"])
            #expect(own.stdout == "a\nb\nc\nd\nx\n")
            #expect(own.stderr.isEmpty)

            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], name: "official-classpath-app.jar", mode: .jvmJar, classpath: officialRuntime.components(separatedBy: ":"), expected: "a\nb\nc\nd\nx\n", expectEmptyStderr: true)
        }
    }
}
#endif
