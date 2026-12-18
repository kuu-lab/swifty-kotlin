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

@Suite
struct JVMMetadataContractTests {
    @Test
    func plansKnownEffectsAndOmitsEmptyContracts() {
        var function = JVMFunction(
            reference: JVMFunctionReference(name: "exercise", parameters: [.boolean, .boolean], result: .unit),
            isPrivate: false,
            locals: [],
            parameterCount: 2,
            instructions: [],
            parameterNames: ["left", "right"],
            isInternal: false
        )
        function.normalReturnConditionParameter = 2
        function.callsInPlaceEffects = [0: .unknown]
        #expect(jvmMetadataContractEffects(for: function).isEmpty)

        function.normalReturnConditionParameter = -1
        #expect(jvmMetadataContractEffects(for: function).isEmpty)

        function.normalReturnConditionParameter = 1
        function.callsInPlaceEffects = [1: .atLeastOnce, 0: .atMostOnce]
        #expect(jvmMetadataContractEffects(for: function) == [
            .normalReturn(parameterReference: 2),
            .callsInPlace(parameterReference: 1, invocation: 0),
            .callsInPlace(parameterReference: 2, invocation: 2)
        ])

        function.normalReturnConditionParameter = nil
        function.callsInPlaceEffects = [0: .exactlyOnce]
        #expect(jvmMetadataContractEffects(for: function) == [
            .callsInPlace(parameterReference: 1, invocation: 1)
        ])
    }
}
