import ParserProofs.SemaObjectsVisibility
import ParserProofs.SemaReceiverExtension
import ParserProofs.Runtime.UnsignedRandomExtensionVisibility
import ParserProofs.Runtime.SemaObjectsVisibilityRuntime

section
namespace ParserProofs.Tests.EntryPointArgumentShape

open ParserProofs.EntryPointArgumentShape

example : resolve { validArrayInput with parameterCount := 0, hasSignature := false } = some .noArguments := by
  decide
example : resolve validArrayInput = some .stringArray := by decide
example : resolve { validArrayInput with arrayProjection := outProjection } = some .stringArray := by decide
example : resolve { validArrayInput with arrayProjection := inProjection } = none := by decide
example : resolve { validArrayInput with arrayProjection := unavailableProjection } = none := by decide
example : resolve { validArrayInput with isSuspend := true } = none := by decide

end ParserProofs.Tests.EntryPointArgumentShape

end

section
namespace ParserProofs.Tests.ObjectLiteralMemberRanges

open ParserProofs

def r (s e : Nat) : OMRange := { startIndex := s, endIndex := e }

#eval omObjectLiteralMemberRanges [20, 1, 5, 6, 8] [r 0 4, r 4 5] == [r 0 5]
#eval omObjectLiteralMemberRanges [17, 5, 20, 6, 20 + 512, 20] [r 0 4, r 4 6] == [r 0 6]
#eval omObjectLiteralMemberRanges [20, 20] [r 0 1, r 1 2] == [r 0 1, r 1 2]
#eval omNeedsBraceContinuation [20, 15, 0] == true
#eval omNeedsBraceContinuation [20, 1, 5, 6] == true
#eval omNeedsBraceContinuation [20, 1, 5, 6, 8] == false
#eval omIsDanglingContextClause [18, 20, 17, 5, 20, 6, 20 + 512] == true
#eval omIsDanglingContextClause [17, 5, 20] == false
#eval omIsDanglingContextClause [20 + 512, 17, 5, 6] == true

end ParserProofs.Tests.ObjectLiteralMemberRanges

end

section
set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.OptInFirstDiagnostics

open ParserProofs.OptInFirstDiagnostics

example : choose [1,0,1,0, 2,0,0,1] 2 = [1,1] := by
  simp [choose, rowWidth, markerAt, optedInAt, levelAt, byteAt, List.range']

example : choose [7,0,0,0, 7,0,0,1, 3,0,0,1, 7,0,0,0] 4 = [0,0,2,1] := by
  simp [choose, rowWidth, markerAt, optedInAt, levelAt, byteAt, List.range']

end ParserProofs.Tests.OptInFirstDiagnostics
end

section
namespace ParserProofs.Tests.OptInMarkerNames

open ParserProofs.OptInMarkerNames

example : markerNames "[pkg.First::class, _Second :: class];pkg.First::class" =
    #["pkg.First", "_Second"] := by native_decide

example : markerNames "Bad:type; Across;::class; 9.Marker.::classNext::class" =
    #["Marker.", "Next"] := by native_decide

end ParserProofs.Tests.OptInMarkerNames
end

end

section
namespace ParserProofs.Tests.TestSuiteHooks

open ParserProofs.TestSuiteHooks

private def hooks : List Hook :=
  [⟨0, false, false, true, true⟩, ⟨1, false, true, true, true⟩,
   ⟨2, true, true, true, false⟩, ⟨3, true, false, true, true⟩,
   ⟨4, false, false, true, false⟩, ⟨5, false, false, false, true⟩,
   ⟨6, true, false, false, false⟩]

private def nameLT (lhs rhs : Nat) : Bool :=
  let rank (index : Nat) := if index == 4 then 0 else if index == 2 then 2 else 1
  rank lhs < rank rhs

example : plan true nameLT hooks = ([2, 3, 4, 0], [3, 0, 5]) := by native_decide

example : plan false nameLT hooks = ([0, 1, 2, 3, 4], [0, 1, 3, 5]) := by decide

example : plan true nameLT [] = ([], []) := by decide +kernel

end ParserProofs.Tests.TestSuiteHooks

end

section

/- Original module: ExtensionCallToShadow. -/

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

end

section

/- Original module: UnsignedRandomExtensionVisibility. -/

set_option warningAsError true

namespace ParserProofs.Tests.UnsignedRandomExtensionVisibility

open ParserProofs.Runtime.UnsignedRandomExtensionVisibility

private def withImports (imports : Array UInt64) (calleeName : UInt64 := 3) : ScanInput :=
  ⟨imports, 0, 0, 1, 2, 3, 3, calleeName⟩

example : (run (withImports #[])).visible = false := by decide
example : (run (withImports #[1, 2, 3, 0, 0])).visible = true := by decide
example : (run (withImports #[1, 2, 3, 4, 0] 4)).visible = true := by decide
example : (run (withImports #[1, 2, 3, 4, 0])).visible = false := by decide
example : (run (withImports #[1, 2, 0, 0, 1])).visible = true := by decide
example : (run (withImports #[1, 2, 0, 0, 0])).visible = true := by decide
example : (run (withImports #[1, 2, 0, 4, 1] 4)).visible = false := by decide
example : (run (withImports #[1, 2, 3, 0, 1])).visible = false := by decide
example : (run (withImports #[1, 4, 3, 0, 0, 1, 2, 3, 0, 0])).visible = true := by decide

end ParserProofs.Tests.UnsignedRandomExtensionVisibility

end

section

/-! ## Opt-in marker name unprefixed packing -/

namespace ParserProofs.Tests.OptInMarkerNameWire

open ParserProofs.Runtime.OptInMarkerNames

private def empty := run ⟨"no marker".toUTF8⟩
private def exactWord := run ⟨"abcdefgh::class".toUTF8⟩
private def partialWord := run ⟨"abcdefghi::class".toUTF8⟩
private def deduplicated := run ⟨"One::class, Two::class, One::class".toUTF8⟩
private def invalid := run ⟨ByteArray.mk #[0xFF]⟩

#guard empty.valid && empty.byteCount == 0 && empty.packedBytes.isEmpty
#guard exactWord.valid && exactWord.byteCount == 8 && exactWord.packedBytes == #[0x6867666564636261]
#guard partialWord.valid && partialWord.byteCount == 9 && partialWord.packedBytes == #[0x6867666564636261, 0x69]
#guard deduplicated.valid && deduplicated.byteCount == 7 && deduplicated.packedBytes == #[0x6F77540A656E4F]
#guard !invalid.valid && invalid.byteCount == 0 && invalid.packedBytes.isEmpty

end ParserProofs.Tests.OptInMarkerNameWire

end
