#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func dataClassPropertyPlanClassifiesJVMTypes() {
        let cases: [(JVMValueType, LeanParser.JVMDataClassEquality, LeanParser.JVMDataClassHashing)] = [
            (.float, .floatingCompare, .primitiveWrapper),
            (.double, .floatingCompare, .primitiveWrapper),
            (.int, .ordinary, .primitiveWrapper),
            (.uint, .ordinary, .unsignedWrapper),
            (.reference("java/lang/Float", nullable: true), .ordinary, .object),
            (.reference("kotlin/UInt", nullable: true), .ordinary, .object),
            (.reference("[Ljava/lang/String;", nullable: true), .ordinary, .objectArray),
            (.reference("[[I", nullable: false), .ordinary, .objectArray),
            (.reference("[I", nullable: true), .ordinary, .primitiveArray),
            (.unsignedArray(.uint, nullable: false), .ordinary, .primitiveArray),
        ]
        for (type, equality, hashing) in cases {
            let plan = LeanParser.jvmDataClassPropertyPlan(type)
            #expect(plan.equality == equality, "\(type)")
            #expect(plan.hashing == hashing, "\(type)")
        }
    }

    @Test
    func dataClassPropertyPlanMatchesKotlincOnJVM() throws {
        try withWorkspace { root in
            try runM11("""
            data class FloatingKey(val f: Float, val d: Double)
            data class IntegerKey(val n: Int)
            data class NullableKey(val f: Float?, val d: Double?, val text: String?)
            data class ArrayKey(val refs: Array<String?>?, val ints: IntArray?)
            data class NestedKey(val arrays: Array<IntArray>)
            data class UnsignedKey(val u: UInt, val values: UIntArray)

            fun main() {
                val nan = FloatingKey(Float.NaN, Double.NaN)
                val otherNaN = FloatingKey(Float.fromBits(0x7FC00123), Double.fromBits(0x7FF8000000000123L))
                println(nan == otherNaN)
                println(nan.hashCode() == otherNaN.hashCode())
                val zero = FloatingKey(0.0f, 0.0)
                val negativeFloat = FloatingKey(-0.0f, 0.0)
                val negativeDouble = FloatingKey(0.0f, -0.0)
                println(zero != negativeFloat)
                println(zero.hashCode() != negativeFloat.hashCode())
                println(zero != negativeDouble)
                println(zero.hashCode() != negativeDouble.hashCode())

                println(IntegerKey(7) == IntegerKey(7))
                println(IntegerKey(7) != IntegerKey(8))
                println(IntegerKey(7).hashCode())

                val empty = NullableKey(null, null, null)
                println(empty == NullableKey(null, null, null))
                println(empty.hashCode())
                println(empty.equals(null))
                println(NullableKey(Float.NaN, Double.NaN, "value") == NullableKey(otherNaN.f, otherNaN.d, "value"))
                println(NullableKey(0.0f, 0.0, null) != NullableKey(-0.0f, 0.0, null))

                val refs = arrayOf<String?>("a", null)
                val ints = intArrayOf(1, 2)
                val arrays = ArrayKey(refs, ints)
                println(arrays == ArrayKey(refs, ints))
                println(arrays != ArrayKey(arrayOf<String?>("a", null), ints))
                println(arrays != ArrayKey(refs, intArrayOf(1, 2)))
                println(arrays.hashCode())
                println(ArrayKey(null, null).hashCode())

                val nested = arrayOf(ints)
                println(NestedKey(nested) == NestedKey(nested))
                println(NestedKey(nested) != NestedKey(arrayOf(ints)))
                println(NestedKey(nested).hashCode() == 31 + ints.hashCode())

                val unsigned = uintArrayOf(4294967295u, 1u)
                println(UnsignedKey(4294967295u, unsigned) == UnsignedKey(4294967295u, unsigned))
                println(UnsignedKey(4294967295u, unsigned) != UnsignedKey(4294967295u, uintArrayOf(4294967295u, 1u)))
                println(UnsignedKey(4294967295u, unsigned).hashCode())
            }
            """, expected: """
            true
            true
            true
            true
            true
            true
            true
            true
            7
            true
            0
            false
            true
            true
            true
            true
            true
            124002
            0
            true
            true
            true
            true
            true
            900

            """, mode: .jvmClass, root: root)

            let classes = root.appendingPathComponent("classes").path
            let disassembly = try javap(["-c", "-p", "-classpath", classes,
                                         "FloatingKey", "IntegerKey", "NullableKey", "ArrayKey", "NestedKey", "UnsignedKey"])
            try #require(disassembly.exitCode == 0, "\(disassembly.stderr)")
            for call in [
                "java/lang/Float.compare:(FF)I",
                "java/lang/Double.compare:(DD)I",
                "java/lang/Float.hashCode:(F)I",
                "java/lang/Double.hashCode:(D)I",
                "java/lang/Integer.hashCode:(I)I",
                "java/util/Objects.equals:(Ljava/lang/Object;Ljava/lang/Object;)Z",
                "java/util/Objects.hashCode:(Ljava/lang/Object;)I",
                "java/util/Arrays.hashCode:([Ljava/lang/Object;)I",
                "java/util/Arrays.hashCode:([I)I",
                "kotlin/UInt.\"hashCode-impl\":(I)I",
            ] {
                #expect(disassembly.stdout.contains(call), "Missing JVM call \(call)")
            }
        }
    }
}
#endif
