@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [0, 2])
    func genericUnitCallbackReturnsUnit(optimization: Int) throws {
        let source = try diffCaseSource("generic_callback_unit_coercion.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "count=1\nvalue=42\ntrue\nwrong type\n",
            moduleName: "GenericUnitCallback",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [0, 2])
    func genericUnitResultIsCoercedWithoutCasting(optimization: Int) throws {
        let source = try diffCaseSource("generic_unit_result_coercion.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "before=false\ncompletion=ok\nresult=kotlin.Unit done=true\nused=kotlin.Unit\ndiscarded=ok\nstring=cast\nexplicit=cast\n",
            moduleName: "GenericUnitResultCoercion",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testDirectHexFormatBuilderDefaultsWithoutStdlibOptIn() throws {
        try compileAndRunKotlin(
            """
            @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
            // KUU-1106: Kotlin 2.2+ HexFormat APIs are stable without stdlib opt-in.
            fun main() {
                val directBuilder = HexFormat.Builder()
                println(directBuilder.upperCase)
                println(directBuilder.number.minLength)
                println(directBuilder.bytes.byteSeparator)
            }
            """,
            expectedOutput: "false\n1\n\n",
            moduleName: "KUU1106HexFormat",
            allowDefaultStdlibLibrary: true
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
