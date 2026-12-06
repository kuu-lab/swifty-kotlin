import ParserProofs.ExtensionCallApplicability

namespace ParserProofs.Tests.ExtensionCallApplicability

open ParserProofs.ExtensionCallApplicability

private def baseFacts : ArgumentFacts := {
  shape := .normal
  mappingFound := true
  rawTypeFound := true
  lambdaParametersEmpty := false
  lambdaParameterCount := 0
  expectedIsFunctionType := false
  expectedFunctionParamCount := 0
  expectedSAMFunctionFound := false
  expectedSAMFunctionParamCount := 0
  expectedIsAny := false
  expectedIsError := false
  expectedContainsAnyTypeParam := false
  hasActualType := true
  actualIsError := false
  actualIsAny := false
  actualContainsAnyTypeParam := false
  parameterContainsAnyTypeParam := false
  isSpread := false
  subtypeMatch := false
  conversionAvailable := false
  integerLiteralFits := false
  actualIsFunctionType := false
  parameterSAMFunctionFound := false
}

-- Constructors compare explicit type arguments with the class type parameter count.
example : explicitTypeArgsMatch true true 3 2 2 = true := by native_decide
example : explicitTypeArgsMatch true true 3 1 2 = false := by native_decide

-- Functions compare against function-owned type parameters after the class prefix.
example : explicitTypeArgsMatch true false 3 2 1 = true := by native_decide
example : explicitTypeArgsMatch true false 3 2 2 = false := by native_decide
example : explicitTypeArgsMatch false false 3 2 0 = true := by native_decide

-- Structural failure rejects before any syntactic or type-level acceptance.
example : argumentActionAtStage .initial { baseFacts with mappingFound := false } = .reject := by native_decide
example : argumentActionAtStage .initial { baseFacts with rawTypeFound := false } = .reject := by native_decide

-- Callable references are accepted without probing subtype/conversion/SAM facts.
example : argumentActionAtStage .initial { baseFacts with shape := ArgumentShape.callableRef } = .accept := by native_decide

-- Permissive normal-argument facts bypass all compatibility probes.
example : argumentActionAtStage .initial { baseFacts with hasActualType := false } = .accept := by native_decide
example : argumentActionAtStage .initial { baseFacts with isSpread := true } = .accept := by native_decide
example : argumentActionAtStage .initial { baseFacts with actualIsAny := true } = .accept := by native_decide

-- The oracle chain preserves production's short-circuit order.
example : argumentActionAtStage .initial baseFacts = .needSubtype := by native_decide
example : argumentActionAtStage .subtype { baseFacts with subtypeMatch := true } = .accept := by native_decide
example : argumentActionAtStage .subtype baseFacts = .needConversion := by native_decide
example : argumentActionAtStage .conversion { baseFacts with conversionAvailable := true } = .accept := by native_decide
example : argumentActionAtStage .conversion baseFacts = .needIntegerLiteral := by native_decide
example : argumentActionAtStage .integerLiteral { baseFacts with integerLiteralFits := true } = .accept := by native_decide
example : argumentActionAtStage .integerLiteral baseFacts = .needParameterSAM := by native_decide
example : argumentActionAtStage .parameterSAM { baseFacts with actualIsFunctionType := true, parameterSAMFunctionFound := true } = .accept := by native_decide
example : argumentActionAtStage .parameterSAM { baseFacts with actualIsFunctionType := true, parameterSAMFunctionFound := false } = .reject := by native_decide

-- Direct function types decide lambda arity without a SAM probe.
example : argumentActionAtStage .initial { baseFacts with shape := ArgumentShape.lambda, lambdaParametersEmpty := true, expectedIsFunctionType := true, expectedFunctionParamCount := 1 } = .accept := by native_decide
example : argumentActionAtStage .initial { baseFacts with shape := ArgumentShape.lambda, lambdaParametersEmpty := true, expectedIsFunctionType := true, expectedFunctionParamCount := 2 } = .reject := by native_decide

-- Non-function lambda expectations request the SAM oracle, then apply the same arity rule.
example : argumentActionAtStage .initial { baseFacts with shape := ArgumentShape.lambda } = .needExpectedSAM := by native_decide
example : argumentActionAtStage .expectedSAM { baseFacts with shape := ArgumentShape.lambda, lambdaParametersEmpty := false, lambdaParameterCount := 2, expectedSAMFunctionFound := true, expectedSAMFunctionParamCount := 2 } = .accept := by native_decide
example : argumentActionAtStage .expectedSAM { baseFacts with shape := ArgumentShape.lambda, lambdaParametersEmpty := false, lambdaParameterCount := 2, expectedSAMFunctionFound := true, expectedSAMFunctionParamCount := 1 } = .reject := by native_decide

-- Unknown/open expectations remain applicable when neither function nor SAM shape exists.
example : argumentActionAtStage .expectedSAM { baseFacts with shape := ArgumentShape.lambda, expectedIsAny := true } = .accept := by native_decide
example : argumentActionAtStage .expectedSAM { baseFacts with shape := ArgumentShape.lambda, expectedContainsAnyTypeParam := true } = .accept := by native_decide
example : argumentActionAtStage .expectedSAM { baseFacts with shape := ArgumentShape.lambda } = .reject := by native_decide

end ParserProofs.Tests.ExtensionCallApplicability
