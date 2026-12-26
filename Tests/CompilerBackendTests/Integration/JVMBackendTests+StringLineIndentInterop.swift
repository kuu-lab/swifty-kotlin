#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func stringLineSequenceMatchesKotlincAndSupportsJavaConsumer() throws {
        try withWorkspace { root in
            let repository = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            let source = try String(
                contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/jvm_string_line_sequence.kt"),
                encoding: .utf8
            )
            try source.write(to: root.appendingPathComponent("hello.kt"), atomically: true, encoding: .utf8)

            let runtime = try m11Runtime()
            let app = try compile(source, root: root, mode: .jvmJar)
            try #require(app.0 == 0, "\(app.1.map(\.message))")

            let appJar = root.appendingPathComponent("hello.jar")
            let runtimeClasspath = appJar.path + ":" + runtime
            let candidate = try java(["-cp", runtimeClasspath, "HelloKt"])
            #expect(candidate.exitCode == 0)
            #expect(candidate.stdout == """
            basic:2
            lf:[a, b]
            crlf:[a, b]
            trailing:[a, b, ]
            empty-count:1
            empty-first:<>
            cr:[a, b]
            char-sequence:[one, two]
            lazy-first:first
            lazy-take:[first, second]
            lazy-repeat:[first, second, third]
            lazy-before:0
            lazy-tracked-first:first
            lazy-after-first:6

            """)
            #expect(candidate.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let referenceJar = root.appendingPathComponent("reference.jar")
            let reference = try java(["-cp", referenceJar.path + ":" + runtime, "HelloKt"])
            #expect(reference.exitCode == 0)
            #expect(reference.stdout == candidate.stdout)
            #expect(reference.stderr.isEmpty)

            try #"""
            import java.util.Iterator;
            import kotlin.sequences.Sequence;

            public final class LineSequenceConsumer {
                public static void main(String[] args) {
                    Sequence<String> lines = HelloKt.lineSequenceForJava("first\nsecond\nthird");
                    Iterator<String> iterator = lines.iterator();
                    System.out.println(iterator.next());
                    System.out.println(iterator.next());
                    System.out.println(iterator.hasNext());
                }
            }
            """#.write(to: root.appendingPathComponent("LineSequenceConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool(
                "javac",
                ["-cp", runtimeClasspath, "LineSequenceConsumer.java"],
                root: root
            )
            let consumer = try java(["-cp", root.path + ":" + runtimeClasspath, "LineSequenceConsumer"])
            #expect(consumer.exitCode == 0)
            #expect(consumer.stdout == "first\nsecond\ntrue\n")
            #expect(consumer.stderr.isEmpty)

            let ownLibrary = try ownStdlibLibrary()
            let ownApp = try m22Build(
                root: root,
                sources: [("hello.kt", source)],
                name: "own.jar",
                classpath: [ownLibrary.path]
            )
            try #require(ownApp.1 == 0, "\(ownApp.2.map(\.message))")
            let ownRuntimeClasspath = ownApp.0.path + ":" + ownLibrary.path
            let ownExecution = try java(["-cp", ownRuntimeClasspath, "HelloKt"])
            #expect(ownExecution.exitCode == 0)
            #expect(ownExecution.stdout == candidate.stdout)
            #expect(ownExecution.stderr.isEmpty)
            let ownConsumer = try java(["-cp", root.path + ":" + ownRuntimeClasspath, "LineSequenceConsumer"])
            #expect(ownConsumer.exitCode == 0)
            #expect(ownConsumer.stdout == "first\nsecond\ntrue\n")
            #expect(ownConsumer.stderr.isEmpty)
        }
    }

    @Test
    func rejectsStringLineSequenceWithArguments() throws {
        try withWorkspace { root in
            let result = try compile(
                "fun main() { println(\"a\\nb\".lineSequence(\"x\")) }",
                root: root,
                mode: .jvmJar
            )
            #expect(result.0 == 1)
            #expect(result.1.contains { $0.severity == .error })
            #expect(!result.1.contains { $0.code == "KSWIFTK-JVM-0001" })
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("hello.jar").path))
        }
    }
}

extension JVMBackendTests {
    @Test
    func replaceIndentMatchesKotlinJvmAndSupportsJavaConsumer() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            fun main() {
                println("a\n b".replaceIndent("&gt;"))
                println("---")
                println("\n    alpha\n      beta\n   gamma\n".replaceIndent(">>"))
                println("  alpha\n\n    beta\n".replaceIndent("x"))
                println("  first\n    \n  last".replaceIndent("|").replace(" ", "_"))
                println(" \n   \n".replaceIndent("!").replace(" ", "_"))
                println("<" + "".replaceIndent(">") + ">")
                println("  default\n  value".replaceIndent())
                println("plain\n  indented\n".replaceIndent(">"))
                println("  first\r\n    second\r third\n".replaceIndent("|").replace("\n", "/"))
            }
            """#
            try source.write(to: root.appendingPathComponent("Main.kt"), atomically: true, encoding: .utf8)

            let candidate = try m22Build(
                root: root,
                sources: [("Main.kt", source)],
                name: "candidate.jar",
                classpath: [library.path]
            )
            try #require(candidate.1 == 0, "\(candidate.2.map(\.message))")

            let runtime = try m11Runtime()
            let candidateRun = try java(["-cp", candidate.0.path + ":" + library.path, "MainKt"])
            _ = try jvmTool("kotlinc", ["-cp", runtime, "Main.kt", "-d", "reference.jar"], root: root)
            let referenceRun = try java([
                "-cp",
                root.appendingPathComponent("reference.jar").path + ":" + runtime,
                "MainKt",
            ])
            let expected = "&gt;a\n&gt; b\n---\n>> alpha\n>>   beta\n>>gamma\nxalpha\nx\nx  beta\n|first\n|__\n|last\n!___\n<>\ndefault\nvalue\n>plain\n>  indented\n| first/|   second/|third\n"
            #expect(candidateRun.stdout == expected)
            #expect(referenceRun.stdout == expected)
            #expect(candidateRun.stdout == referenceRun.stdout)
            #expect(candidateRun.stderr.isEmpty)
            #expect(referenceRun.stderr.isEmpty)

            let javaSource = #"""
            public final class JavaConsumer {
                public static void main(String[] args) throws Exception {
                    Class<?> facade = Class.forName("kotlin.text.StringsKt");
                    java.lang.reflect.Method method = facade.getMethod("replaceIndent", String.class, String.class);
                    String value = (String) method.invoke(null, "a\n b", "&gt;");
                    System.out.println(value.replace("\n", "/"));
                }
            }
            """#
            try javaSource.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "JavaConsumer.java"], root: root)
            let javaRun = try java(["-cp", root.path + ":" + library.path, "JavaConsumer"])
            #expect(javaRun.stdout == "&gt;a/&gt; b\n")
            #expect(javaRun.stderr.isEmpty)
        }
    }

    @Test
    func prependIndentAndReplaceIndentByMarginMatchKotlinJvm() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            fun main() {
                val text = "Hello\nWorld"
                val margin = "\n    |Hello\n    |World\n"
                println(text.prependIndent().replace(" ", "_"))
                println(text.prependIndent("  ").replace(" ", "_"))
                println(text.prependIndent(">>"))
                println("a\n\nb".prependIndent("  ").replace(" ", "_"))
                println("a\n  \nb".prependIndent(" ").replace(" ", "_"))
                println(margin.replaceIndentByMargin("> ", "|"))
                println(margin.replaceIndentByMargin().replace("\n", "/"))
            }
            """#
            try source.write(to: root.appendingPathComponent("Main.kt"), atomically: true, encoding: .utf8)

            let candidate = try m22Build(
                root: root,
                sources: [("Main.kt", source)],
                name: "candidate.jar",
                classpath: [library.path]
            )
            try #require(candidate.1 == 0, "\(candidate.2.map(\.message))")
            #expect(!candidate.2.map(\.message).joined(separator: "\n").contains("Unresolved member function"))

            let runtime = try m11Runtime()
            let candidateRun = try java(["-cp", candidate.0.path + ":" + library.path, "MainKt"])
            _ = try jvmTool("kotlinc", ["-cp", runtime, "Main.kt", "-d", "reference.jar"], root: root)
            let referenceRun = try java([
                "-cp",
                root.appendingPathComponent("reference.jar").path + ":" + runtime,
                "MainKt",
            ])
            #expect(candidateRun.stdout == referenceRun.stdout)
            #expect(candidateRun.stdout.hasPrefix("____Hello\n____World\n__Hello\n__World\n>>Hello\n>>World\n"))
            #expect(candidateRun.stderr.isEmpty)
            #expect(referenceRun.stderr.isEmpty)
        }
    }

    @Test(arguments: ["null", "1"])
    func replaceIndentRejectsInvalidNewIndent(argument: String) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let result = try m22Build(
                root: root,
                sources: [("Invalid.kt", "fun main() { println(\"text\".replaceIndent(\(argument))) }")],
                name: "invalid.jar",
                classpath: [library.path]
            )
            #expect(result.1 != 0)
            let messages = result.2.map(\.message).joined(separator: "\n").lowercased()
            #expect(!messages.contains("unresolved member function 'replaceindent'"))
            #expect(messages.contains("argument type mismatch"))
        }
    }
}
#endif
