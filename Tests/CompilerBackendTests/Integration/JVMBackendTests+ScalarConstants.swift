#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func scalarCompanionConstantsExecuteOnJVM(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let result = try compile("""
            class Fake {
                companion object {
                    val MAX_VALUE: Int = 42
                    val MIN_VALUE: Int = -7
                }
            }
            fun main() {
                println(Int.MIN_VALUE)
                println(Int.MAX_VALUE)
                println(Long.MIN_VALUE)
                println(Long.MAX_VALUE)
                println(Byte.MIN_VALUE)
                println(Byte.MAX_VALUE)
                println(Short.MIN_VALUE)
                println(Short.MAX_VALUE)
                println(Char.MIN_VALUE.code)
                println(Char.MAX_VALUE.code)
                println(Char.MIN_HIGH_SURROGATE.code)
                println(Char.MAX_HIGH_SURROGATE.code)
                println(Char.MIN_LOW_SURROGATE.code)
                println(Char.MAX_LOW_SURROGATE.code)
                println(Char.MIN_SURROGATE.code)
                println(Char.MAX_SURROGATE.code)
                println(UInt.MIN_VALUE)
                println(UInt.MAX_VALUE)
                println(UByte.MIN_VALUE)
                println(UByte.MAX_VALUE)
                println(UShort.MIN_VALUE)
                println(UShort.MAX_VALUE)
                println(ULong.MIN_VALUE)
                println(ULong.MAX_VALUE)
                println(Int.SIZE_BITS)
                println(Int.SIZE_BYTES)
                println(Long.SIZE_BITS)
                println(Byte.SIZE_BITS)
                println(Char.SIZE_BYTES)
                println(Double.NaN)
                println(Double.POSITIVE_INFINITY)
                println(Double.NEGATIVE_INFINITY)
                println(Double.MIN_VALUE)
                println(Double.MAX_VALUE)
                println(Float.NaN)
                println(Float.POSITIVE_INFINITY)
                println(Float.NEGATIVE_INFINITY)
                println(Float.MIN_VALUE)
                println(Float.MAX_VALUE)
                println(Double.SIZE_BITS)
                println(Float.SIZE_BYTES)
                println(kotlin.Int.MAX_VALUE)
                println(Int.Companion.MIN_VALUE)
                println(java.lang.Math.PI)
                println(java.lang.Math.E)
                println(Fake.MAX_VALUE)
                println(Fake.MIN_VALUE)
            }
            """, root: root, mode: mode, classpath: [library.path])
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let execution = try java(["-cp", output.path + ":" + library.path, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == """
            -2147483648
            2147483647
            -9223372036854775808
            9223372036854775807
            -128
            127
            -32768
            32767
            0
            65535
            55296
            56319
            56320
            57343
            55296
            57343
            0
            4294967295
            0
            255
            0
            65535
            0
            18446744073709551615
            32
            4
            64
            8
            2
            NaN
            Infinity
            -Infinity
            4.9E-324
            1.7976931348623157E308
            NaN
            Infinity
            -Infinity
            1.4E-45
            3.4028235E38
            64
            4
            2147483647
            -2147483648
            3.141592653589793
            2.718281828459045
            42
            -7
            """ + "\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
