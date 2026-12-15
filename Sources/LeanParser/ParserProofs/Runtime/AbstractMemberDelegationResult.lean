import ParserProofs.AbstractMemberDelegation

namespace ParserProofs.Runtime.AbstractMemberDelegationResult

open ParserProofs.AbstractMemberDelegation

structure Input where
  resultsEqual : UInt8
  requiredMutable : UInt8
  hasTypeParameters : UInt8

structure Result where
  matchPlan : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match resultMatch (input.resultsEqual != 0) (input.requiredMutable != 0)
      (input.hasTypeParameters != 0) with
  | .reject => ⟨0⟩
  | .accept => ⟨1⟩
  | .checkSubtype => ⟨2⟩

end ParserProofs.Runtime.AbstractMemberDelegationResult
