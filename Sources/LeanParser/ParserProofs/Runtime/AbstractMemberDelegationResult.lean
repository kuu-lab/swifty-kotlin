import ParserProofs.AbstractMemberDelegation

namespace ParserProofs.Runtime.AbstractMemberDelegationResult

open ParserProofs.AbstractMemberDelegation

structure Input where
  resultsEqual : Bool
  requiredMutable : Bool
  hasTypeParameters : Bool

structure Result where
  matchPlan : ResultMatch

-- @describe scalar
def run (input : Input) : Result :=
  ⟨resultMatch input.resultsEqual input.requiredMutable input.hasTypeParameters⟩

end ParserProofs.Runtime.AbstractMemberDelegationResult
