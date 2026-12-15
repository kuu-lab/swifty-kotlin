namespace ParserProofs.Runtime.InPlaceParameter

structure InPlaceParameterInput where
  hasParameter : UInt8
  isInline : UInt8
  allowsNonLocalReturn : UInt8
  hasCallsInPlaceEffect : UInt8

structure InPlaceParameterResult where
  isInPlace : UInt8

def isInPlaceParameter (input : InPlaceParameterInput) : Bool :=
  input.hasParameter != 0 &&
    ((input.isInline != 0 && input.allowsNonLocalReturn != 0) || input.hasCallsInPlaceEffect != 0)

-- @describe scalar
def run (input : InPlaceParameterInput) : InPlaceParameterResult :=
  ⟨if isInPlaceParameter input then 1 else 0⟩

theorem missingParameterIsNotInPlace (input : InPlaceParameterInput)
    (missing : input.hasParameter = 0) : isInPlaceParameter input = false := by
  simp [isInPlaceParameter, missing]

theorem matchingContractIsInPlace (input : InPlaceParameterInput)
    (resolved : input.hasParameter ≠ 0) (matching : input.hasCallsInPlaceEffect ≠ 0) :
    isInPlaceParameter input = true := by
  simp [isInPlaceParameter, resolved, matching]

end ParserProofs.Runtime.InPlaceParameter
