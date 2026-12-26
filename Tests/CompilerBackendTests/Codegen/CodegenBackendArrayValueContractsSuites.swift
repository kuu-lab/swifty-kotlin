#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendArrayConversionTests {
    private static let legacyArrayConversionIRCallees = [
        "@kk_array_toMutableList(", "@__kk_array_copyOf(", "@__kk_array_toList(",
    ]

    /// Codegen declares the full runtime ABI surface up front regardless of
    /// use (unlike the fully-deleted `kk_map_*` symbols `CodegenBackendMapHOFTests`
    /// checks for), so a still-live bridge always appears as a bare `declare`
    /// — only a `call ... @name(` site would mean a redirect fired.
    private func expectNoLegacyArrayConversionIR(_ ir: String) {
        for legacy in Self.legacyArrayConversionIRCallees {
            #expect(!ir.contains("call i64 \(legacy)"), "the legacy rewrite \(legacy) must not be called from codegen")
        }
    }

    @Test
    func arrayConversionsKeepSourceCalleesThroughStdlibArtifact() throws {
        let source = """
        fun main() {
            val ints = intArrayOf(1, 2, 3)
            val longs = longArrayOf(1L, 2L, 3L)
            val generic = arrayOf(1, 2, 3)
            println(ints.toList())
            println(ints.toMutableList())
            println(longs.toMutableList())
            println(generic.toList())
            println(generic.toMutableList())
            println(ints.sliceArray(0..1).toList())
            println(ints.reversedArray().toList())
            println(ints.asList())
            println(ints.copyOf().toList())
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "ArrayConversionArtifactIR",
                emit: .llvmIR,
                outputPath: outputBase
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            let llvmPath = try #require(ctx.generatedLLVMIRPath)
            expectNoLegacyArrayConversionIR(try String(contentsOfFile: llvmPath, encoding: .utf8))
        }
    }
}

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

@Suite
struct CodegenBackendArrayJoinToStringTests {

    @Test func testCodegenPrimitiveArrayJoinToStringAssertionsInsideStringReturningFunction() throws {
        let source = """
        import kotlin.test.*

        fun box(): String {
            assertEquals("1, 2, 3", intArrayOf(1, 2, 3).joinToString())
            assertEquals("4, 5, 6", longArrayOf(4L, 5L, 6L).joinToString())
            assertEquals("7, 8, 9", shortArrayOf(7.toShort(), 8.toShort(), 9.toShort()).joinToString())
            assertEquals("10, 11, 12", byteArrayOf(10.toByte(), 11.toByte(), 12.toByte()).joinToString())
            assertEquals("abc", charArrayOf('a', 'b', 'c').joinToString(""))
            assertEquals("1.5, 2.5, -3.5", floatArrayOf(1.5f, 2.5f, -3.5f).joinToString())
            assertEquals("4.5, 5.5, -6.5", doubleArrayOf(4.5, 5.5, -6.5).joinToString())
            assertEquals("13, 14, 4294967295", uintArrayOf(13u, 14u, 4294967295u).joinToString())
            assertEquals("15, 16, 17", ulongArrayOf(15.toULong(), 16.toULong(), 17.toULong()).joinToString())
            assertEquals("18, 19, 40000", ushortArrayOf(18.toUShort(), 19.toUShort(), 40000.toUShort()).joinToString())
            assertEquals("20, 21, 200", ubyteArrayOf(20.toUByte(), 21.toUByte(), 200.toUByte()).joinToString())
            return "OK"
        }

        fun main() { println(box()) }
        """

        try assertKotlinOutput(
            source,
            moduleName: "PrimitiveArrayJoinToStringAssertionsInBox",
            expected: "OK\n"
        )
    }

}
#endif
