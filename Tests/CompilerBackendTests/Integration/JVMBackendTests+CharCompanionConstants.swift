#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    // KUU-4702..4707: the JVM consumer contracts declared only MIN/MAX_VALUE
    // and SIZE_* on Char.Companion, so the surrogate constants were unresolved.
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibCharCompanionSurrogateConstants(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        fun main() {
            println(Char.MAX_HIGH_SURROGATE.code)
            println(Char.MAX_LOW_SURROGATE.code)
            println(Char.MAX_SURROGATE.code)
            println(Char.MAX_VALUE.code)
            println(Char.MIN_HIGH_SURROGATE.code)
            println(Char.MIN_LOW_SURROGATE.code)
            println(Char.MIN_SURROGATE.code)
            println(Char.MIN_VALUE.code)
            println(Char.SIZE_BITS)
            println(Char.SIZE_BYTES)
            val high: Char = Char.Companion.MIN_HIGH_SURROGATE
            println(high == Char.MIN_SURROGATE)
        }
        """,
            expected: "56319\n57343\n57343\n65535\n55296\n56320\n55296\n0\n16\n2\ntrue\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}
#endif
