#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu4314KotlinInternalAnnotationsCompileAndRun() throws {
        let source = """
        import kotlin.internal.InlineOnly
        import kotlin.internal.KsNoInline
        import kotlin.internal.KsSymbolName
        import kotlin.internal.NonStableParameterNames
        import kotlin.internal.OnlyInputTypes

        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @InlineOnly
        inline fun inlineOnlyDoubled(x: Int): Int = x + x

        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @KsNoInline
        fun noInlineSum(a: Int, b: Int): Int = a + b

        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @NonStableParameterNames
        fun unstableParams(a: Int, b: Int): Int = a * b

        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        fun <@OnlyInputTypes T> firstOf(x: T, y: T): T = x

        fun main() {
            println(inlineOnlyDoubled(21))
            println(noInlineSum(20, 22))
            println(unstableParams(6, 7))
            println(firstOf("a", "b"))
        }
        """
        try assertJVMOutput(source, expected: "42\n42\n42\na\n", mode: .jvmClass)
    }
}

extension JVMBackendTests {
    @Test
    func kuu4524JavaWildcardClassReceiverCompilesAndRuns() throws {
        try withWorkspace { root in
            let classJava = root.appendingPathComponent("java/lang/Class.java")
            try FileManager.default.createDirectory(at: classJava.deletingLastPathComponent(), withIntermediateDirectories: true)
            try """
            package java.lang;
            public class Class<T> { }
            """.write(to: classJava, atomically: true, encoding: .utf8)

            let typesJava = root.appendingPathComponent("dep/Types.java")
            try FileManager.default.createDirectory(at: typesJava.deletingLastPathComponent(), withIntermediateDirectories: true)
            try """
            package dep;
            public final class Types {
                public static Class<?> type() { return Types.class; }
            }
            """.write(to: typesJava, atomically: true, encoding: .utf8)

            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "java/lang/Class.java", "dep/Types.java"], root: root)
            let dependency = root.appendingPathComponent("deps.jar")
            _ = try jvmTool("jar", ["cf", dependency.path, "-C", "deps", "."], root: root)

            let source = """
            import dep.Types
            fun <T> Class<T>.render(): String = "ok"
            fun main() { println(Types.type().render()) }
            """
            let classpath = dependency.path
            try assertJVMOutputInWorkspace(source, root: root, expected: "ok\n", mode: .jvmClass, classpath: [classpath], useJarLauncher: false)
        }
    }
}


extension JVMBackendTests {
    @Test
    func inlineOnlyMethodsHavePrivateJvmAccessButPublicKotlinMetadata() throws {
        try withWorkspace { root in
            let source = """
            fun main() {
                println(42.takeIf { it > 0 })
                println(42.takeUnless { it > 0 })
                val a = intArrayOf(1, 2, 3)
                println(a.copyOf(4).joinToString(","))
                println(a.copyOf().joinToString(","))
                val m = linkedMapOf("a" to 2, "b" to 4)
                println(m.count())
                println(m.firstNotNullOf { if (it.value > 2) it.key else null })
                println(m.firstNotNullOfOrNull { if (it.value > 5) it.key else null })
                val nullable: List<String>? = null
                println(nullable.orEmpty().size)
                println("AbC".lowercase())
                println("AbC".uppercase())
                println("AbC".reversed())
                println("abc".replaceFirstChar { it.uppercaseChar() })
                println("abc".replaceFirstChar { it.uppercase() + "!" })
                println(listOf(1,2,3).map { it * 2 }.joinToString(","))
            }
            """
            let official = try m11Runtime()
            let own = try ownStdlibLibrary().path
            let declarations = try javap(["-p", "-classpath", own, "kotlin.StandardKt"])
            try #require(declarations.exitCode == 0, "\(declarations.stderr)")
            #expect(declarations.stdout.split(separator: "\n").contains {
                $0.contains("private static final") && $0.contains("takeIf(")
            })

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
                let run = try java(["-cp", artifact.path + ":" + own, "HelloKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == expected.stdout)
                #expect(run.stderr.isEmpty)
            }
        }
    }
}

#endif
