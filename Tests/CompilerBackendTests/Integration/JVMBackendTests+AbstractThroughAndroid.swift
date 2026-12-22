#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func ownStdlibAlsoPreservesReceiverAndNonLocalReturns() throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        var calls = 0
        fun source(): String { calls++; return "value" }
        fun returned(): Int { 7.also { return it + 1 }; return 0 }
        fun main() {
            val value = source().also { println(it) }.also { println(it.length) }
            println(value)
            println(calls)
            val empty: String? = null
            println(empty.also { println(it == null) } == null)
            println(returned())
            val callback: (Int) -> Unit = { println(it * 2) }
            println(9.also(callback))
        }
        """,
            expected: "value\n5\nvalue\n1\ntrue\ntrue\n8\n18\n9\n",
            mode: .jvmClass,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}

extension JVMBackendTests {
    @Test
    func androidClasspathUsesMutableResourceFieldsAndEnumSupertypes() throws {
        let info = JVMClassInfo(name: "Resources$raw", flags: 0x31, superclass: "java/lang/Object", interfaces: [], methods: [])
        #expect(info.isRuntimeStaticField(JVMForeignField(name: "agenda", descriptor: "I", access: 9, constantValue: .int(0))))
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api;
            public final class Resources {
                public interface Period { int number(); }
                public enum Day implements Period {
                    FIRST, SECOND;
                    public int number() { return ordinal() + 1; }
                }
            }
            """
            try dependency.write(to: root.appendingPathComponent("Resources.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            let compiled = try jvmTool("javac", ["-d", classes.path, "Resources.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import api.Resources.Day
            import api.Resources.Period
            import java.util.Locale
            fun index(period: Period): Int = period.number()
            fun main() {
                println(index(Day.SECOND))
                println(Locale.forLanguageTag("ja-JP").language)
            }
            """
            let classpath = [classes.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "2\nja\n")
        }
    }
}
#endif
