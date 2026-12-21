#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendPrimitiveArrayEdgeCasesTests {

    @Test
    func testPrimitiveArrayIndexingExtensions() throws {
        let source = """
        fun main() {
            val doubles = doubleArrayOf(1.5, 2.5, 1.5)
            println(doubles.lastIndex)
            println(doubles.indices)
            println(doubles.indexOf(2.5))
            println(doubles.indexOf(3.5))
            println(doubleArrayOf(Double.NaN).indexOf(Double.NaN))
            println(doubleArrayOf(0.0).indexOf(-0.0))

            val floats = floatArrayOf(1.5f, 2.5f, 1.5f)
            println(floats.lastIndex)
            println(floats.indices)
            println(floats.indexOf(2.5f))
            println(floats.indexOf(3.5f))
            println(floatArrayOf(Float.NaN).indexOf(Float.NaN))
            println(floatArrayOf(0.0f).indexOf(-0.0f))

            val shorts = shortArrayOf(1, 2, 1)
            println(shorts.lastIndex)
            println(shorts.indices)
            println(shorts.indexOf(2))
            println(shorts.indexOf(3))

            val booleans = booleanArrayOf(true, false, true)
            println(booleans.lastIndex)
            println(booleans.indices)
            println(booleans.indexOf(true))
            println(booleans.indexOf(false))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "PrimitiveArrayIndexingExtensions",
            expected: """
            2
            0..2
            1
            -1
            -1
            0
            2
            0..2
            1
            -1
            -1
            0
            2
            0..2
            1
            -1
            2
            0..2
            0
            1
            """ + "\n"
        )
    }

    @Test
    func testArrayReceiverExtensionBareSizeMatchesExplicitReceiver() throws {
        let source = """
        fun CharArray.bareSize(): Int = size
        fun CharArray.explicitSize(): Int = this.size
        fun IntArray.bareSize(): Int = size
        fun IntArray.explicitSize(): Int = this.size
        fun IntArray.localSize(): Int {
            val size = 41
            return size
        }
        fun String.bareLength(): Int = length
        class Box(val size: Int) {
            fun bareSize(): Int = size
        }

        fun main() {
            val chars = charArrayOf('a', 'b', 'c', 'd')
            val ints = intArrayOf(2, 4, 6)
            println("${chars.bareSize()}:${chars.explicitSize()}")
            println("${ints.bareSize()}:${ints.explicitSize()}")
            println("${charArrayOf().bareSize()}:${intArrayOf().bareSize()}")
            println("${"abc".bareLength()}:${Box(27).bareSize()}")
            println(ints.localSize())
        }
        """
        try assertKotlinOutput(source, moduleName: "ArrayReceiverBareSize", expected: "4:4\n3:3\n0:0\n3:27\n41\n")
    }

    @Test
    func testUShortArrayConstructorsPreserveZeroAndSignedStorageSemantics() throws {
        let source = """
        @file:Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
        fun main() {
            try {
                UShortArray(-1)
                println("no throw")
            } catch (e: NegativeArraySizeException) {
                println("negative: ${e.message}")
            }

            println(UShortArray(0).size)

            val zeros = UShortArray(3)
            println(zeros[0].toInt())

            val storage = shortArrayOf(1, -1)
            val values = UShortArray(storage)
            val signedView = values.asShortArray()
            println(values.size)
            println(signedView[0])
            println(signedView[1])
            signedView[0] = -2
            println(storage[0])
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "UShortArrayConstructors",
            expected: "negative: -1\n0\n0\n2\n1\n-1\n-2\n"
        )
    }

    @Test
    func testArrayContentDeepToString() throws {
        let source = """
        fun main() {
            val nested = arrayOf(arrayOf(1, 2), arrayOf("x", "y"), intArrayOf(3, 4))
            println(nested.contentDeepToString())

            val self = arrayOfNulls<Any>(1)
            self[0] = self
            println(self.contentDeepToString())
        }
        """
        try assertKotlinOutput(source, moduleName: "ArrayContentDeepToString", expected: "[[1, 2], [x, y], [3, 4]]\n[[...]]\n")
    }

    @Test
    func testArrayContentDeepHashCode() throws {
        let source = """
        fun main() {
            val left = arrayOf(arrayOf(1, 2), arrayOf("x"))
            val same = arrayOf(arrayOf(1, 2), arrayOf("x"))
            val differentNested = arrayOf(arrayOf(1, 3), arrayOf("x"))
            val shallowSameShape = arrayOf(arrayOf(1, 2), arrayOf("x"))

            println(left.contentDeepHashCode() == same.contentDeepHashCode())
            println(left.contentDeepHashCode() == differentNested.contentDeepHashCode())
            println(left.contentHashCode() == shallowSameShape.contentHashCode())

            val primitiveLeft = arrayOf(intArrayOf(1, 2), booleanArrayOf(true, false))
            val primitiveSame = arrayOf(intArrayOf(1, 2), booleanArrayOf(true, false))
            val primitiveDifferent = arrayOf(intArrayOf(1, 2), booleanArrayOf(false, true))
            println(primitiveLeft.contentDeepHashCode() == primitiveSame.contentDeepHashCode())
            println(primitiveLeft.contentDeepHashCode() == primitiveDifferent.contentDeepHashCode())
        }
        """
        try assertKotlinOutput(source, moduleName: "ArrayContentDeepHashCode", expected: "true\nfalse\nfalse\ntrue\nfalse\n")
    }

    @Test
    func testArrayContentDeepEquals() throws {
        let source = """
        fun main() {
            val left = arrayOf(arrayOf(1, 2), arrayOf("x"))
            val same = arrayOf(arrayOf(1, 2), arrayOf("x"))
            val differentNested = arrayOf(arrayOf(1, 3), arrayOf("x"))
            val shallowSameShape = arrayOf(arrayOf(1, 2), arrayOf("x"))

            println(left.contentDeepEquals(same))
            println(left.contentDeepEquals(differentNested))
            println(left.contentEquals(shallowSameShape))

            val primitiveLeft = arrayOf(intArrayOf(1, 2), booleanArrayOf(true, false))
            val primitiveSame = arrayOf(intArrayOf(1, 2), booleanArrayOf(true, false))
            val primitiveDifferent = arrayOf(intArrayOf(1, 2), booleanArrayOf(false, true))
            println(primitiveLeft.contentDeepEquals(primitiveSame))
            println(primitiveLeft.contentDeepEquals(primitiveDifferent))
        }
        """
        try assertKotlinOutput(source, moduleName: "ArrayContentDeepEquals", expected: "true\nfalse\nfalse\ntrue\nfalse\n")
    }
}
#endif
