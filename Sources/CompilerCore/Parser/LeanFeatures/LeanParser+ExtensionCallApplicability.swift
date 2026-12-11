import Foundation

/// Syntactic argument shape shared with `ExtensionCallApplicability.lean`.
enum LeanExtensionCallArgumentShape: UInt8 {
    case normal = 0
    case lambda = 1
    case callableRef = 2
}

/// Oracle stage shared with `ExtensionCallApplicability.lean`.
enum LeanExtensionCallOracleStage: UInt8 {
    case initial = 0
    case expectedSAM = 1
    case subtype = 2
    case conversion = 3
    case integerLiteral = 4
    case parameterSAM = 5
}

/// Host action returned by the Lean applicability policy.
enum LeanExtensionCallArgumentAction: UInt8 {
    case accept = 0
    case reject = 1
    case needExpectedSAM = 2
    case needSubtype = 3
    case needConversion = 4
    case needIntegerLiteral = 5
    case needParameterSAM = 6
}

/// Mutable host-side fact accumulator for one argument. Oracle fields are
/// filled only when Lean requests that oracle, preserving the production
/// short-circuit order and avoiding repeated type computations.
struct LeanExtensionCallArgumentFacts {
    var shape: LeanExtensionCallArgumentShape = .normal
    var mappingFound = false
    var rawTypeFound = false
    var lambdaParametersEmpty = false
    var lambdaParameterCount: UInt64 = 0
    var expectedIsFunctionType = false
    var expectedFunctionParamCount: UInt64 = 0
    var expectedSAMFunctionFound = false
    var expectedSAMFunctionParamCount: UInt64 = 0
    var expectedIsAny = false
    var expectedIsError = false
    var expectedContainsAnyTypeParam = false
    var hasActualType = false
    var actualIsError = false
    var actualIsAny = false
    var actualContainsAnyTypeParam = false
    var parameterContainsAnyTypeParam = false
    var isSpread = false
    var subtypeMatch = false
    var conversionAvailable = false
    var integerLiteralFits = false
    var actualIsFunctionType = false
    var parameterSAMFunctionFound = false

    func input(stage: LeanExtensionCallOracleStage) -> ExtensionCallArgumentApplicabilityInput {
        ExtensionCallArgumentApplicabilityInput(
            stage: stage.rawValue,
            shape: shape.rawValue,
            mappingFound: mappingFound,
            rawTypeFound: rawTypeFound,
            lambdaParametersEmpty: lambdaParametersEmpty,
            lambdaParameterCount: lambdaParameterCount,
            expectedIsFunctionType: expectedIsFunctionType,
            expectedFunctionParamCount: expectedFunctionParamCount,
            expectedSAMFunctionFound: expectedSAMFunctionFound,
            expectedSAMFunctionParamCount: expectedSAMFunctionParamCount,
            expectedIsAny: expectedIsAny,
            expectedIsError: expectedIsError,
            expectedContainsAnyTypeParam: expectedContainsAnyTypeParam,
            hasActualType: hasActualType,
            actualIsError: actualIsError,
            actualIsAny: actualIsAny,
            actualContainsAnyTypeParam: actualContainsAnyTypeParam,
            parameterContainsAnyTypeParam: parameterContainsAnyTypeParam,
            isSpread: isSpread,
            subtypeMatch: subtypeMatch,
            conversionAvailable: conversionAvailable,
            integerLiteralFits: integerLiteralFits,
            actualIsFunctionType: actualIsFunctionType,
            parameterSAMFunctionFound: parameterSAMFunctionFound
        )
    }
}

extension LeanParser {
    static func extensionCallTypeArgumentsMatch(
        hasExplicitTypeArgs: Bool,
        isConstructor: Bool,
        typeParameterCount: Int,
        classTypeParameterCount: Int,
        explicitTypeArgCount: Int
    ) -> Bool {
        guard let result = runWordBatch([ExtensionCallTypeArgumentsInput(
            hasExplicitTypeArgs: hasExplicitTypeArgs,
            isConstructor: isConstructor,
            typeParameterCount: UInt64(max(typeParameterCount, 0)),
            classTypeParameterCount: UInt64(max(classTypeParameterCount, 0)),
            explicitTypeArgCount: UInt64(max(explicitTypeArgCount, 0))
        )])?.first else {
            preconditionFailure("Lean extension-call type argument checking is unavailable")
        }
        return result.accepted
    }

    static func extensionCallArgumentAction(
        facts: LeanExtensionCallArgumentFacts,
        stage: LeanExtensionCallOracleStage
    ) -> LeanExtensionCallArgumentAction {
        guard let result = runWordBatch([facts.input(stage: stage)])?.first,
              let action = LeanExtensionCallArgumentAction(rawValue: result.action)
        else {
            preconditionFailure("Lean extension-call applicability returned an invalid action")
        }
        return action
    }
}
