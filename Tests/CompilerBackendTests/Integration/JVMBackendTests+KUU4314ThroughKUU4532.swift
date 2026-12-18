#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4314KotlinInternalAnnotationsCompileAndRun(mode: EmitMode) throws {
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
        try assertJVMOutput(source, expected: "42\n42\n42\na\n", mode: mode)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4524JavaWildcardClassReceiverCompilesAndRuns(mode: EmitMode) throws {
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
            let classpath = mode == .jvmJar ? dependency.path : root.appendingPathComponent("deps").path
            try assertJVMOutputInWorkspace(source, root: root, expected: "ok\n", mode: mode, classpath: [classpath], useJarLauncher: false)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4532ArrayWithIndex(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                for ((index, value) in intArrayOf(10, 20, 30).withIndex()) {
                    println(index + value)
                }
                val indexed = intArrayOf(1, 2).withIndex()
                for ((index, value) in indexed) println("$index:$value")
                val strings = arrayOf("a", "b")
                for ((index, value) in strings.withIndex()) println("$index=$value")
            }
            """, expected: "10\n21\n32\n0:1\n1:2\n0=a\n1=b\n", mode: mode, root: root)
        }
    }
}
#endif
