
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

-- @describe scalar ParserProofs.Runtime.InPlaceParameter.run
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

namespace ParserProofs.Runtime.DeferredMutation

open ParserProofs.Runtime.InPlaceParameter

structure ScopeEvidence where
  isCurrentLocalFunction : Bool
  isMarkedInPlace : Bool
  parameter : InPlaceParameterInput

def scopeIsDeferred (scope : ScopeEvidence) : Bool :=
  !scope.isCurrentLocalFunction && !scope.isMarkedInPlace && !isInPlaceParameter scope.parameter

def isDeferredMutation (scopes : List ScopeEvidence) : Bool :=
  if scopes.getLast?.any (·.isCurrentLocalFunction) then false
  else scopes.any scopeIsDeferred

theorem currentLocalFunctionAtEndIsDirect (scopes : List ScopeEvidence) (scope : ScopeEvidence)
    (h : scope.isCurrentLocalFunction = true) :
    isDeferredMutation (scopes ++ [scope]) = false := by
  simp [isDeferredMutation, h]

theorem deferredExactlyWhenSomeScopeIsDeferred (scopes : List ScopeEvidence)
    (h : scopes.getLast?.any (·.isCurrentLocalFunction) = false) :
    isDeferredMutation scopes = true ↔ ∃ scope ∈ scopes, scopeIsDeferred scope = true := by
  simp [isDeferredMutation, h]

structure DeferredMutationInput where
  words : Array UInt64

structure DeferredMutationResult where
  isDeferred : Bool

-- One word per enclosing scope, outermost first. Bits 0–1 hold the current-local-function
-- and marked-in-place flags. Bits 2–5 hold the four parameter facts in declaration order.
private def decodeScope (word : UInt64) : ScopeEvidence :=
  let bit := fun (index : UInt64) => ((word >>> index) &&& 1) != 0
  ⟨bit 0, bit 1, ⟨bit 2, bit 3, bit 4, bit 5⟩⟩

-- @describe word ParserProofs.Runtime.DeferredMutation.run
def run (input : DeferredMutationInput) : DeferredMutationResult :=
  ⟨isDeferredMutation (input.words.toList.map decodeScope)⟩

end ParserProofs.Runtime.DeferredMutation
