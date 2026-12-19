namespace ParserProofs.Runtime.InPlaceParameter

structure InPlaceParameterInput where
  hasParameter : Bool
  isInline : Bool
  allowsNonLocalReturn : Bool
  hasCallsInPlaceEffect : Bool

structure InPlaceParameterResult where
  isInPlace : Bool

def isInPlaceParameter (input : InPlaceParameterInput) : Bool :=
  input.hasParameter &&
    ((input.isInline && input.allowsNonLocalReturn) || input.hasCallsInPlaceEffect)

-- @describe scalar
def run (input : InPlaceParameterInput) : InPlaceParameterResult :=
  ⟨isInPlaceParameter input⟩

theorem missingParameterIsNotInPlace (input : InPlaceParameterInput)
    (missing : input.hasParameter = false) : isInPlaceParameter input = false := by
  simp [isInPlaceParameter, missing]

theorem matchingContractIsInPlace (input : InPlaceParameterInput)
    (resolved : input.hasParameter = true) (matching : input.hasCallsInPlaceEffect = true) :
    isInPlaceParameter input = true := by
  simp [isInPlaceParameter, resolved, matching]

end ParserProofs.Runtime.InPlaceParameter
