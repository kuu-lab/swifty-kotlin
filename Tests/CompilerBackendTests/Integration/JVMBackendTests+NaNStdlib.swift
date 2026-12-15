#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibNaNPredicates(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        fun main() {
            println((0.0 / 0.0).isNaN())
            println((0.0f / 0.0f).isNaN())
            println((1.0 / 0.0).isNaN())
            println((-1.0f / 0.0f).isNaN())
            println(0.0.isNaN())
            println((-0.0f).isNaN())
            println(Double.NaN.isNaN())
            println(Float.Companion.NaN.isNaN())
            println(Double.POSITIVE_INFINITY)
            println(Float.NEGATIVE_INFINITY)
            println(Double.MIN_VALUE > 0.0)
            println(Float.MIN_VALUE > 0.0f)
            println(Double.MAX_VALUE > Double.MIN_VALUE)
            println(Float.MAX_VALUE > Float.MIN_VALUE)
            println(Double.SIZE_BITS)
            println(Float.SIZE_BYTES)
        }
        """,
            expected: "true\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\ntrue\nInfinity\n-Infinity\ntrue\ntrue\ntrue\ntrue\n64\n4\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}
#endif
