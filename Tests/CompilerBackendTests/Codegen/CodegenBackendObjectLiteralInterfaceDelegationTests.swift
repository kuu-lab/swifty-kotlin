#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite struct CodegenBackendObjectLiteralInterfaceDelegationTests {

    // Cached stdlib execution is exercised by classes_delegation.kt in the Native differential lane.
    @Test
    func anonymousObjectDelegateExecutesWithSourceStdlib() throws {
        try compileAndRunKotlin(
            diffCaseSource("anonymous_object_interface_delegation.kt"),
            expectedOutput: "hi\n",
            moduleName: "AnonymousObjectDelegation",
            allowDefaultStdlibLibrary: false
        )
    }
}
#endif
