import ParserProofs.SemaReceiverExtension

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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
example : explicitTypeArgsMatch true true 3 2 2 = true := by decide
example : explicitTypeArgsMatch true true 3 1 2 = false := by decide

-- Functions compare against function-owned type parameters after the class prefix.
example : explicitTypeArgsMatch true false 3 2 1 = true := by decide
example : explicitTypeArgsMatch true false 3 2 2 = false := by decide
example : explicitTypeArgsMatch false false 3 2 0 = true := by decide

-- Structural failure rejects before any syntactic or type-level acceptance.
example : argumentActionAtStage .initial { baseFacts with mappingFound := false } = .reject := by decide
example : argumentActionAtStage .initial { baseFacts with rawTypeFound := false } = .reject := by decide

-- Callable references are accepted without probing subtype/conversion/SAM facts.
example : argumentActionAtStage .initial { baseFacts with shape := ArgumentShape.callableRef } = .accept := by decide

-- Permissive normal-argument facts bypass all compatibility probes.
example : argumentActionAtStage .initial { baseFacts with hasActualType := false } = .accept := by decide
example : argumentActionAtStage .initial { baseFacts with isSpread := true } = .accept := by decide
example : argumentActionAtStage .initial { baseFacts with actualIsAny := true } = .accept := by decide

-- The oracle chain preserves production's short-circuit order.
example : argumentActionAtStage .initial baseFacts = .needSubtype := by decide
example : argumentActionAtStage .subtype { baseFacts with subtypeMatch := true } = .accept := by decide
example : argumentActionAtStage .subtype baseFacts = .needConversion := by decide
example : argumentActionAtStage .conversion { baseFacts with conversionAvailable := true } = .accept := by decide
example : argumentActionAtStage .conversion baseFacts = .needIntegerLiteral := by decide
example : argumentActionAtStage .integerLiteral { baseFacts with integerLiteralFits := true } = .accept := by decide
example : argumentActionAtStage .integerLiteral baseFacts = .needParameterSAM := by decide
example : argumentActionAtStage .parameterSAM { baseFacts with actualIsFunctionType := true, parameterSAMFunctionFound := true } = .accept := by decide
example : argumentActionAtStage .parameterSAM { baseFacts with actualIsFunctionType := true, parameterSAMFunctionFound := false } = .reject := by decide

-- Direct function types decide lambda arity without a SAM probe.
example : argumentActionAtStage .initial { baseFacts with shape := ArgumentShape.lambda, lambdaParametersEmpty := true, expectedIsFunctionType := true, expectedFunctionParamCount := 1 } = .accept := by decide
example : argumentActionAtStage .initial { baseFacts with shape := ArgumentShape.lambda, lambdaParametersEmpty := true, expectedIsFunctionType := true, expectedFunctionParamCount := 2 } = .reject := by decide

-- Non-function lambda expectations request the SAM oracle, then apply the same arity rule.
example : argumentActionAtStage .initial { baseFacts with shape := ArgumentShape.lambda } = .needExpectedSAM := by decide
example : argumentActionAtStage .expectedSAM { baseFacts with shape := ArgumentShape.lambda, lambdaParametersEmpty := false, lambdaParameterCount := 2, expectedSAMFunctionFound := true, expectedSAMFunctionParamCount := 2 } = .accept := by decide
example : argumentActionAtStage .expectedSAM { baseFacts with shape := ArgumentShape.lambda, lambdaParametersEmpty := false, lambdaParameterCount := 2, expectedSAMFunctionFound := true, expectedSAMFunctionParamCount := 1 } = .reject := by decide

-- Unknown/open expectations remain applicable when neither function nor SAM shape exists.
example : argumentActionAtStage .expectedSAM { baseFacts with shape := ArgumentShape.lambda, expectedIsAny := true } = .accept := by decide
example : argumentActionAtStage .expectedSAM { baseFacts with shape := ArgumentShape.lambda, expectedContainsAnyTypeParam := true } = .accept := by decide
example : argumentActionAtStage .expectedSAM { baseFacts with shape := ArgumentShape.lambda } = .reject := by decide

end ParserProofs.Tests.ExtensionCallApplicability
end

section
namespace ParserProofs.Tests.ExtensionShadowFilter

open ParserProofs.ExtensionShadowFilter

private def row (id : Nat) (bundled : Bool) : ShadowCandidate :=
  { id := id
    fqName := 1
    receiver := 2
    params := 3
    returnType := 4
    typeParamArity := 0
    isSuspend := false
    isBundled := bundled
    signaturePresent := true }

private def userRow (id : Nat) : ShadowCandidate := row id false
private def bundledRow (id : Nat) : ShadowCandidate := row id true

-- A user-side twin suppresses the bundled copy regardless of relative order.
example : survivorIndices [userRow 1, bundledRow 2] = [0] := by decide
example : survivorIndices [bundledRow 2, userRow 1] = [1] := by decide

-- A bundled candidate without any user twin survives.
example : survivorIndices [bundledRow 2] = [0] := by decide
example : shadowFilter [bundledRow 2] = [bundledRow 2] := by decide

-- Duplicate entries of one symbol never suppress each other.
example : survivorIndices [bundledRow 2, bundledRow 2] = [0, 1] := by decide
example : survivorIndices [userRow 1, userRow 1] = [0, 1] := by decide

-- Two distinct bundled copies of the same signature are both suppressed by
-- one user twin, keeping input order for the survivor.
example : survivorIndices [bundledRow 2, userRow 1, bundledRow 3] = [1] := by decide

-- A user twin whose signature failed to resolve does not suppress.
example : survivorIndices [bundledRow 2, { userRow 1 with signaturePresent := false }] = [0, 1] := by
  decide

-- A bundled candidate whose own signature is missing is never matched and
-- survives even when a user-side signature twin exists.
example : survivorIndices [{ bundledRow 2 with signaturePresent := false }, userRow 1] = [0, 1] := by
  decide

-- Each compared component is load-bearing: differing in exactly one field
-- leaves the bundled candidate alive.
example : survivorIndices [bundledRow 2, { userRow 1 with fqName := 9 }] = [0, 1] := by decide
example : survivorIndices [bundledRow 2, { userRow 1 with receiver := 9 }] = [0, 1] := by decide
example : survivorIndices [bundledRow 2, { userRow 1 with params := 9 }] = [0, 1] := by decide
example : survivorIndices [bundledRow 2, { userRow 1 with returnType := 9 }] = [0, 1] := by decide
example : survivorIndices [bundledRow 2, { userRow 1 with typeParamArity := 1 }] = [0, 1] := by
  decide
example : survivorIndices [bundledRow 2, { userRow 1 with isSuspend := true }] = [0, 1] := by
  decide

-- An exact match in every component still suppresses when the arity and the
-- suspend flag line up.
example : survivorIndices [
    { userRow 1 with typeParamArity := 2, isSuspend := true },
    { bundledRow 2 with typeParamArity := 2, isSuspend := true }] = [0] := by decide

-- Bundled entries never suppress one another, and unrelated user entries
-- survive alongside suppressed bundled copies.
example : survivorIndices [bundledRow 2, bundledRow 3, userRow 1, { userRow 4 with fqName := 7 }] =
    [2, 3] := by decide

-- Empty input filters to empty output.
example : survivorIndices [] = [] := by decide
example : shadowFilter ([] : List ShadowCandidate) = [] := by decide

end ParserProofs.Tests.ExtensionShadowFilter
end
