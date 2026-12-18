@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testTickerThroughBundledStdlib(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*
            import kotlinx.coroutines.channels.*

            @OptIn(ObsoleteCoroutinesApi::class)
            fun main() = runBlocking {
                val t = ticker(10, 0)
                t.receive()
                t.cancel()
                println("ticker-ok")
            }
            """,
            expectedOutput: "ticker-ok\n",
            moduleName: "KUU1676Ticker",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testUnitHashCodeUsesStableNonzeroIdentity() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu3466_unit_hashcode.kt", file: #filePath),
            expectedOutput: String(repeating: "true\n", count: 5),
            moduleName: "KUU3466UnitHashCode",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testUnsignedArrayToString() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3307_unsigned_array_to_string.kt", file: #filePath),
            expectedOutput: """
            ULongArray(storage=[])
            ULongArray(storage=[0, -9223372036854775808, -1])
            ULongArray(storage=[0, -9223372036854775808, -1])
            UIntArray(storage=[0, -2147483648, -1])
            UIntArray(storage=[0, -2147483648, -1])
            UByteArray(storage=[0, -128, -1])
            UByteArray(storage=[0, -128, -1])
            UShortArray(storage=[0, -32768, -1])
            UShortArray(storage=[0, -32768, -1])
            ULongArray(storage=[0, -9223372036854775808, -1])
            UIntArray(storage=[0, -2147483648, -1])
            UByteArray(storage=[0, -128, -1])
            UShortArray(storage=[0, -32768, -1])

            """,
            moduleName: "KUU3307UnsignedArrayToString",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func unsignedPrefixIncrementDecrementBoxesIntoAny(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_2917_unsigned_prefix_increment_decrement_boxing.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU2917UnsignedPrefixBoxing",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [true, false])
    func ulongNarrowLiteralSlotBoxesAsULongIntoAny(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3790_ulong_narrow_literal_incdec_boxing.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU3790ULongNarrowLiteralBoxing",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func weakReferenceRetainsTypeAcrossErasure(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("weak_reference_nominal_type.kt", file: #filePath),
            expectedOutput: "true\ntrue\ntrue\nfalse\n",
            moduleName: "WeakReferenceNominalType",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
