@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func genericUnitCallbackReturnsUnit(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("generic_callback_unit_coercion.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "count=1\nvalue=42\ntrue\nwrong type\n",
            moduleName: "GenericUnitCallback",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func genericUnitResultIsCoercedWithoutCasting(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("generic_unit_result_coercion.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "before=false\ncompletion=ok\nresult=kotlin.Unit done=true\nused=kotlin.Unit\ndiscarded=ok\nstring=cast\nexplicit=cast\n",
            moduleName: "GenericUnitResultCoercion",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testStableHexFormatBuilder(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
            // KUU-1106: Kotlin 2.2+ HexFormat APIs are stable without stdlib opt-in.
            fun main() {
                val directBuilder = HexFormat.Builder()
                println(directBuilder.upperCase)
                println(directBuilder.number.minLength)
                println(directBuilder.bytes.byteSeparator)
                println(255.toHexString())
                println(255L.toHexString())
                println(byteArrayOf(1, 2).toHexString())
                println("ff".hexToInt())
                println("ff".hexToLong())
                println("ff".hexToShort())
                println("ff".hexToUByte())
                println("ff".hexToUShort())
                println("ff".hexToUInt())
                println("ff".hexToULong())
                println("0102".hexToByteArray().toHexString())
                println(byteArrayOf(1, 2, 3).toHexString(1, 3))
                println(HexFormat {}.upperCase)
                println(255.toHexString(HexFormat.UpperCase))
                val format = HexFormat {
                    upperCase = true
                    number {
                        prefix = "0x"
                        removeLeadingZeros = true
                        minLength = 4
                    }
                    bytes {
                        byteSeparator = ":"
                        bytePrefix = "["
                        byteSuffix = "]"
                    }
                }
                val byteOptions: HexFormat.BytesHexFormat = format.bytes
                val numberOptions: HexFormat.NumberHexFormat = format.number
                println(byteOptions.byteSeparator)
                println(numberOptions.minLength)
                println(255.toHexString(format))
                println("0x00FF".hexToInt(format))
                val encoded = byteArrayOf(1, -1).toHexString(format)
                println(encoded)
                println(encoded.hexToByteArray(format).toHexString())
                println(255.toHexString(HexFormat { number.removeLeadingZeros = true }))
            }
            """,
            expectedOutput: "false\n1\n\n000000ff\n00000000000000ff\n0102\n255\n255\n255\n255\n255\n255\n255\n0102\n0203\nfalse\n000000FF\n:\n4\n0x00FF\n255\n[01]:[FF]\n01ff\nff\n",
            moduleName: "KUU1106HexFormat",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testAnySmartcastFloatingComparisonsUseIEEEOperators() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_2899_any_smartcast_ieee_comparisons.kt", file: #filePath),
            expectedOutput: try diffCaseSource("kuu_2899_any_smartcast_ieee_comparisons.expected", file: #filePath),
            moduleName: "KUU2899IEEE754SmartcastComparisons",
            allowDefaultStdlibLibrary: false,
            expectedStderr: "",
            requireNoCompilerDiagnostics: true
        )
    }
}
