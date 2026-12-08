#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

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
