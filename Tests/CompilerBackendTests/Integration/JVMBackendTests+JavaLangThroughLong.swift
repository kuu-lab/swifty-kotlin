#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func javaLangDefaultImportIllegalAccessError(mode: EmitMode) throws {
        try assertJVMOutput("fun main() { println(IllegalAccessError() != null) }", expected: "true\n", mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func javaLangConstantsExceptionsAndArraycopy(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        import java.lang.IllegalArgumentException
        fun main() {
            println(Math.PI); println(Math.E)
            val values = intArrayOf(1, 2, 3, 4)
            System.arraycopy(values, 0, values, 1, 3)
            println(values.joinToString())
            val objects = arrayOf("a", "b", "c")
            System.arraycopy(objects, 1, objects, 0, 2)
            println(objects.joinToString())
            try { System.arraycopy(null, 0, objects, 0, 0) }
            catch (e: NullPointerException) { println("null") }
            try { System.arraycopy(values, 0, values, 0, -1) }
            catch (e: IndexOutOfBoundsException) { println("bounds") }
            try { throw IllegalArgumentException("expected") }
            catch (e: kotlin.IllegalArgumentException) { println(e.message) }
        }
        """,
            expected: "3.141592653589793\n2.718281828459045\n1, 1, 2, 3\nb, c, c\nnull\nbounds\nexpected\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}

extension JVMBackendTests {
    @Test
    func javaLocaleExposesEnglishAndJapaneseFields() throws {
        try assertJVMOutput(
            """
                            import java.util.Locale
                            fun main() {
                                println(Locale.ENGLISH.language)
                                println(Locale.JAPANESE.language)
                                println(Locale.JAPAN.language)
                            }
                            """,
            expected: "en\nja\nja\n",
            moduleName: "M22",
            inputName: "Main.kt",
            classpath: [],
            mainClass: "MainKt",
useJarLauncher: false,
                        javaOptions: ["-Xverify:all"]
        )
    }
}

extension JVMBackendTests {
    @Test
    func javaLongConstantsPreserveMinimumValueAndType() throws {
        try withWorkspace { root in
            let javaSource = """
                package dep;
                public class RowIds {
                    public static final long INVALID = Long.MIN_VALUE;
                    public static final long FIRST = 1L;
                }
                """
            try javaSource.write(to: root.appendingPathComponent("RowIds.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "RowIds.java"], root: root)
            let source = """
                import dep.RowIds

                const val invalid: Long = RowIds.INVALID
                const val first: Long = RowIds.FIRST

                fun main() {
                    println(invalid)
                    println(first)
                    println(RowIds.INVALID)
                    println(RowIds.FIRST)
                }
                """
            let dependencies = root.appendingPathComponent("deps").path
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: [dependencies])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let result = try java(["-jar", root.appendingPathComponent("hello.jar").path])
            #expect(result.stdout == "-9223372036854775808\n1\n-9223372036854775808\n1\n")
        }
    }
}
#endif
