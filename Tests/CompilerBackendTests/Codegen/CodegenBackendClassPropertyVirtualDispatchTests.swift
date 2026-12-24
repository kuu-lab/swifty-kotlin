#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendClassPropertyVirtualDispatchTests {

    @Test
    func testOverriddenBareDefaultAccessorsDispatchThroughGenericBase() throws {
        let source = try diffCaseSource("overridden_bare_property_accessors.kt")
            .replacingOccurrences(of: "    println(\"OK\")\n", with: "")
        try assertKotlinOutput(
            source,
            moduleName: "KUU3607BareDefaultAccessors",
            expected: "",
            optLevel: OptimizationLevel.O0,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }
}
#endif
