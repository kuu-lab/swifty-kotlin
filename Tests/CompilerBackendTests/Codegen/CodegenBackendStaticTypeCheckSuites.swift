#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendEnumAnyTypeChecksTests {

    @Test
    func testCodegenStaticallyTypedEnumAnswersTypeChecks() throws {
        let source = try diffCaseSource("bug225_enum_type_checks.kt")

        try assertKotlinOutput(
            source,
            moduleName: "EnumStaticTypeChecks",
            expected:
                """
                true
                true
                true
                true
                enum-yes
                label-yes
                BRONZE
                SILVER
                GOLD
                BRONZE
                """
                + "\n",
            allowDefaultStdlibLibrary: false
        )
    }
}

@Suite
struct CodegenBackendNumericIsCheckExecutionTests {

    @Test
    func testCodegenIsCheckDistinguishesConcretePrimitiveTypesWithoutAny() throws {
        let source = """
        fun main() {
            val x: Int = 5
            println(x is Int)
            println(x is Long)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "IsCheckDistinguishesConcretePrimitiveTypesWithoutAny",
            expected:
                """
                true
                false
                """
                + "\n"
        )
    }
}
#endif
