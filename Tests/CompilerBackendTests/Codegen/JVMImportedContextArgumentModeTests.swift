@testable import CompilerCore
import Testing

@Suite struct JVMImportedContextArgumentModeTests {
    @Test(arguments: [false, true])
    func explicitFacadeCountsContextAndExtensionReceiverAsParameters(hasReceiver: Bool) {
        let expectedParameterCount = hasReceiver ? 6 : 5
        for hasMapping in [false, true] {
            #expect(LeanParser.jvmImportedContextArgumentMode(
                contextCount: 2, sourceCount: 3, signatureContextCount: 0,
                signatureParameterCount: expectedParameterCount, hasReceiver: hasReceiver,
                hasContextMapping: hasMapping
            ) == .explicit)
        }
        for wrongCount in [expectedParameterCount - 1, expectedParameterCount + 1] {
            #expect(LeanParser.jvmImportedContextArgumentMode(
                contextCount: 2, sourceCount: 3, signatureContextCount: 0,
                signatureParameterCount: wrongCount, hasReceiver: hasReceiver, hasContextMapping: false
            ) == .invalid)
        }
    }

    @Test(arguments: [false, true])
    func implicitContextRequiresMatchingContextCountAndNoExplicitMapping(hasReceiver: Bool) {
        #expect(LeanParser.jvmImportedContextArgumentMode(
            contextCount: 2, sourceCount: 3, signatureContextCount: 2, signatureParameterCount: 3,
            hasReceiver: hasReceiver, hasContextMapping: false
        ) == .implicit)
        #expect(LeanParser.jvmImportedContextArgumentMode(
            contextCount: 2, sourceCount: 3, signatureContextCount: 2, signatureParameterCount: 3,
            hasReceiver: hasReceiver, hasContextMapping: true
        ) == .invalid)
        #expect(LeanParser.jvmImportedContextArgumentMode(
            contextCount: 2, sourceCount: 3, signatureContextCount: 1, signatureParameterCount: 3,
            hasReceiver: hasReceiver, hasContextMapping: false
        ) == .invalid)
    }
}
