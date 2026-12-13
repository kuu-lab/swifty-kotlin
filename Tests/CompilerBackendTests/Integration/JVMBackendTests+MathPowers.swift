#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibMathPowers(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        let source = """
        import kotlin.math.pow
        fun main() {
            println(2.0.pow(3.0)); println(2.0.pow(-3))
            println(4.0f.pow(0.5f)); println(2.0f.pow(-2))
            println((-2.0).pow(3)); println((-2.0f).pow(3))
            val invalid = (-2.0).pow(0.5)
            println(invalid != invalid)
            println(1.0 / (-0.0).pow(3)); println(1.0f / (-0.0f).pow(3))
            println(0.0.pow(0)); println(1.0.pow(2147483647))
        }
        """
        try assertJVMOutput(source, expected: "8.0\n0.125\n2.0\n0.25\n-8.0\n-8.0\ntrue\n-Infinity\n-Infinity\n1.0\n1.0\n", mode: mode, classpath: [library.path], useJarLauncher: false)
    }
}
#endif
