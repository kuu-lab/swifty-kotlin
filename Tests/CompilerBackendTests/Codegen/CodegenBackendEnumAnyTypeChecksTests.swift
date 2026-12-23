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
#endif
