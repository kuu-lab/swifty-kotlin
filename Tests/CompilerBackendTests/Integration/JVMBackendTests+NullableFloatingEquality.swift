#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func nullableFloatingEqualityPreservesIEEEAndObjectFallbacks(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun doubleEq(a: Double?, b: Double?) = a == b
            fun doubleNe(a: Double?, b: Double?) = a != b
            fun floatEq(a: Float?, b: Float?) = a == b
            fun floatNe(a: Float?, b: Float?) = a != b
            fun anyDoubleEq(a: Any?, b: Double?) = a == b
            fun anyFloatEq(a: Any?, b: Float?) = a == b

            fun main() {
                println(doubleEq(Double.NaN, Double.NaN))
                println(doubleNe(Double.NaN, Double.NaN))
                println(doubleEq(0.0, -0.0))
                println(doubleNe(0.0, -0.0))
                println(doubleEq(null, null))
                println(doubleEq(null, 0.0))
                println(doubleEq(0.0, null))
                println(doubleNe(null, 0.0))

                println(floatEq(Float.NaN, Float.NaN))
                println(floatNe(Float.NaN, Float.NaN))
                println(floatEq(0.0f, -0.0f))
                println(floatNe(0.0f, -0.0f))
                println(floatEq(null, null))
                println(floatEq(null, 0.0f))
                println(floatEq(0.0f, null))
                println(floatNe(null, 0.0f))

                println(anyDoubleEq(Double.NaN, Double.NaN))
                println(anyDoubleEq(0.0, -0.0))
                println(anyFloatEq(Float.NaN, Float.NaN))
                println(anyFloatEq(0.0f, -0.0f))
            }
            """, expected: "false\ntrue\ntrue\nfalse\ntrue\nfalse\nfalse\ntrue\nfalse\ntrue\ntrue\nfalse\ntrue\nfalse\nfalse\ntrue\ntrue\nfalse\ntrue\nfalse\n", mode: mode, root: root)
        }
    }
}
#endif
