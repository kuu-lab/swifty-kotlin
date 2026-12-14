@testable import CompilerCore
import Testing

@Suite struct JVMImportedContextArgumentModeTests {
    @Test
    func explicitFacadeCountsContextAndExtensionReceiverAsParameters() {
        #expect(LeanParser.jvmImportedContextArgumentMode(
            contextCount: 2, sourceCount: 3, signatureContextCount: 0,
            signatureParameterCount: 6, hasReceiver: true, hasContextMapping: false
        ) == .explicit)
    }

    @Test
    func implicitContextRequiresMatchingContextCountAndNoExplicitMapping() {
        #expect(LeanParser.jvmImportedContextArgumentMode(
            contextCount: 2, sourceCount: 3, signatureContextCount: 2, signatureParameterCount: 3,
            hasReceiver: false, hasContextMapping: false
        ) == .implicit)
        #expect(LeanParser.jvmImportedContextArgumentMode(
            contextCount: 2, sourceCount: 3, signatureContextCount: 2, signatureParameterCount: 3,
            hasReceiver: false, hasContextMapping: true
        ) == .invalid)
    }
}
