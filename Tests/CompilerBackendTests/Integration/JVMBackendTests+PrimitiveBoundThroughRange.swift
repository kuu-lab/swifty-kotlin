#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledPrimitiveCollectionConversionsLinkAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                println(listOf<Float>(1.5f, -0.0f, Float.NaN).toFloatArray().contentToString())
                println(listOf<Byte>(-128, 127).toByteArray().contentToString())
                println(listOf(1L, Long.MAX_VALUE).toLongArray().contentToString())
                println(emptyList<Float>().toFloatArray().size)
            }
            """
            try source.write(to: root.appendingPathComponent("Conversions.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Conversions.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "ConversionsKt"])
            #expect(run.stdout == "[1.5, -0.0, NaN]\n[-128, 127]\n[1, 9223372036854775807]\n0\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func elvisOnNonNullPrimitiveSkipsFallback() throws {
        let source = """
        fun left(): Boolean { println("left"); return true }
        fun right(): Boolean { println("right"); return false }
        fun maybe(value: Boolean?): Boolean = value ?: right()
        fun main() {
            println(left() ?: right())
            println(maybe(null))
            println(maybe(true))
        }
        """
        try assertJVMOutput(source, expected: "left\ntrue\nright\nfalse\ntrue\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test
    func primitiveRangeBoundsResolveAgainstOwnJvmStdlib() throws {
        let own = try ownStdlibLibrary()
        let source = """
        fun main() {
            println((-1).coerceAtLeast(1))
            println(3L.coerceAtMost(1L))
            println(4.toByte().coerceAtMost(2.toByte()))
            println((-4).toShort().coerceAtLeast((-2).toShort()))
            println(1.5f.coerceAtMost(1.0f))
            println(Double.NaN.coerceAtLeast(0.0).isNaN())
            println(1.0 / (-0.0).coerceAtLeast(0.0))
        }
        """
        try assertJVMOutput(source, expected: "1\n1\n2\n-2\n1.0\ntrue\n-Infinity\n", moduleName: "M22", inputName: "Main.kt", classpath: [own.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
