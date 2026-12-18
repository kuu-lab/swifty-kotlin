#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedKotlinExtensionPropertiesBridgeTheirValueClassCarrier() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            @JvmInline value class Pixels(val raw: Float)
            val Int.pixels: Pixels get() = Pixels(toFloat())
            val Long.pixels: Pixels get() = Pixels(toFloat() + 1f)
            val baseline: Pixels get() = Pixels(2f)
            fun raw(pixels: Pixels): Float = pixels.raw
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.pixels
            import api.raw
            import api.baseline
            fun main() {
                println(raw(4.pixels))
                println(raw(4L.pixels))
                println(raw(baseline))
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "4.0\n5.0\n2.0\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func closeFinallyLinksPrecompiledKotlinUseAndPreservesThePrimaryException() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import java.io.Closeable

            class Resource(private val failure: Throwable? = null) : Closeable {
                override fun close() {
                    println("close")
                    if (failure != null) throw failure
                }
            }
            fun main() {
                val missing: Resource? = null
                missing.use { println(it == null) }
                Resource().use { println("body") }
                try {
                    Resource(IllegalStateException("close failure")).use {}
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
                val same = IllegalArgumentException("same")
                try {
                    Resource(same).use { throw same }
                } catch (error: IllegalArgumentException) {
                    println(error === same)
                    println(error.suppressed.size)
                }
            }
            """
            try source.write(to: root.appendingPathComponent("CloseProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["CloseProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", app.path + ":" + official, "CloseProbeKt"])
            let candidate = try java(["-Xverify:all", "-cp", app.path + ":" + own.path, "CloseProbeKt"])
            #expect(candidate.stdout == reference.stdout)
        }
    }
}
#endif
