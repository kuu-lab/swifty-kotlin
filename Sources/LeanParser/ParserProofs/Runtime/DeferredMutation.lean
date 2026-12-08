import ParserProofs.Runtime.InPlaceParameter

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
  isDeferred : UInt8

-- One word per enclosing scope, outermost first. Bits 0–1 hold the current-local-function
-- and marked-in-place flags. Bits 2–5 hold the four parameter facts in declaration order.
private def decodeScope (word : UInt64) : ScopeEvidence :=
  let bit := fun (index : UInt64) => ((word >>> index) &&& 1).toUInt8
  ⟨bit 0 != 0, bit 1 != 0, ⟨bit 2, bit 3, bit 4, bit 5⟩⟩

-- @describe word
def run (input : DeferredMutationInput) : DeferredMutationResult :=
  ⟨if isDeferredMutation (input.words.toList.map decodeScope) then 1 else 0⟩

end ParserProofs.Runtime.DeferredMutation
