@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct ExternalPhysicalSignaturePlannerTests {
    @Test
    func runtimeABIStringHandlesVarargsAndThrownChannelArePlannedInOrder() throws {
        let plan = try #require(LeanExternalPhysicalSignaturePlanner.plan(.init(
            parameters: [
                .init(logicalStringAggregate: true, isVararg: false, abiKind: .handle),
                .init(logicalStringAggregate: false, isVararg: true, abiKind: .other),
                .init(logicalStringAggregate: true, isVararg: false, abiKind: .other),
            ],
            hasRuntimeSpec: true,
            abiParameterCountMatches: true,
            isRawNumericComparisonHelper: false,
            appendThrownChannel: true,
            returnConversionLogicalStringAggregate: true,
            returnFallbackLogicalStringAggregate: true,
            returnABIKind: .handle
        )))

        #expect(plan.parameterResolutions == [.int, .any, .original])
        #expect(plan.physicalParameterKinds == [.word, .word, .stringAggregate, .outPointer])
        #expect(plan.returnResolution == .int)
        #expect(plan.physicalReturnKind == .word)
    }

    @Test
    func sourceStringAggregateRemainsStructuralWithoutRuntimeABIOverride() throws {
        let plan = try #require(LeanExternalPhysicalSignaturePlanner.plan(.init(
            parameters: [
                .init(logicalStringAggregate: true, isVararg: false, abiKind: .other),
            ],
            hasRuntimeSpec: false,
            abiParameterCountMatches: false,
            isRawNumericComparisonHelper: false,
            appendThrownChannel: false,
            returnConversionLogicalStringAggregate: true,
            returnFallbackLogicalStringAggregate: true,
            returnABIKind: .other
        )))

        #expect(plan.parameterResolutions == [.original])
        #expect(plan.physicalParameterKinds == [.stringAggregate])
        #expect(plan.returnResolution == .original)
        #expect(plan.physicalReturnKind == .stringAggregate)
    }

    @Test
    func rawNumericIntptrParametersAndReturnUseWordABI() throws {
        let plan = try #require(LeanExternalPhysicalSignaturePlanner.plan(.init(
            parameters: [
                .init(logicalStringAggregate: false, isVararg: false, abiKind: .intptr),
                .init(logicalStringAggregate: false, isVararg: false, abiKind: .intptr),
            ],
            hasRuntimeSpec: true,
            abiParameterCountMatches: true,
            isRawNumericComparisonHelper: true,
            appendThrownChannel: false,
            returnConversionLogicalStringAggregate: false,
            returnFallbackLogicalStringAggregate: false,
            returnABIKind: .intptr
        )))

        #expect(plan.parameterResolutions == [.int, .int])
        #expect(plan.physicalParameterKinds == [.word, .word])
        #expect(plan.returnResolution == .int)
        #expect(plan.physicalReturnKind == .word)
    }
}
