#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite struct CodegenBackendObjectLiteralInterfaceDelegationTests {

    @Test(arguments: [true, false])
    func anonymousObjectDelegateExecutes(_ allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            diffCaseSource("anonymous_object_interface_delegation.kt"),
            expectedOutput: "hi\n",
            moduleName: "AnonymousObjectDelegation",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
#endif
