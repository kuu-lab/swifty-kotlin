#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func closeableUseSupportsNonLocalReturnsAndSuppressedFailures() throws {
        let own = try ownStdlibLibrary()
        let source = """
        import java.io.Closeable

        class Resource(private val failure: Throwable?) : Closeable {
            override fun close() {
                println("close")
                if (failure != null) throw failure
            }
        }

        fun early(): Int {
            Resource(null).use { return 42 }
        }

        fun main() {
            val missing: Resource? = null
            println(missing.use { it == null })
            println(early())
            try {
                Resource(IllegalStateException("close failure")).use { println("body") }
            } catch (error: IllegalStateException) {
                println(error.message)
            }
            try {
                Resource(IllegalStateException("suppressed")).use {
                    throw IllegalArgumentException("primary")
                }
            } catch (error: IllegalArgumentException) {
                println(error.message)
                println(error.suppressed[0].message)
            }
        }
        """
        try assertJVMOutput(source, expected: "true\nclose\n42\nbody\nclose\nclose failure\nclose\nprimary\nsuppressed\n", moduleName: "M22", inputName: "Main.kt", classpath: [own.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
