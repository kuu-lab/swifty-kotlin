import ParserProofs.AbstractMemberDelegation

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.AbstractMemberDelegationResult

open ParserProofs.AbstractMemberDelegation

structure Input where
  resultsEqual : UInt8
  requiredMutable : UInt8
  hasTypeParameters : UInt8

structure Result where
  matchPlan : UInt8

-- @describe scalar ParserProofs.Runtime.AbstractMemberDelegationResult.run
def run (input : Input) : Result :=
  match resultMatch (input.resultsEqual != 0) (input.requiredMutable != 0)
      (input.hasTypeParameters != 0) with
  | .reject => ⟨0⟩
  | .accept => ⟨1⟩
  | .checkSubtype => ⟨2⟩

end ParserProofs.Runtime.AbstractMemberDelegationResult
end

section
namespace ParserProofs.Runtime.AbstractMemberDelegationShape

open ParserProofs.AbstractMemberDelegation

structure Input where
  providedName : UInt32
  requiredName : UInt32
  providedKind : UInt8
  requiredKind : UInt8
  providedParameterCount : UInt64
  requiredParameterCount : UInt64
  providedHasExtensionReceiver : UInt8
  requiredHasExtensionReceiver : UInt8
  providedSuspend : UInt8
  requiredSuspend : UInt8
  providedMutable : UInt8
  requiredMutable : UInt8

structure Result where
  eligible : UInt8

-- @describe scalar ParserProofs.Runtime.AbstractMemberDelegationShape.run
def run (input : Input) : Result :=
  let provided : MemberShape :=
    ⟨input.providedName, input.providedKind, input.providedParameterCount,
      input.providedHasExtensionReceiver != 0, input.providedSuspend != 0, input.providedMutable != 0⟩
  let required : MemberShape :=
    ⟨input.requiredName, input.requiredKind, input.requiredParameterCount,
      input.requiredHasExtensionReceiver != 0, input.requiredSuspend != 0, input.requiredMutable != 0⟩
  ⟨if shapeMatches provided required then 1 else 0⟩

end ParserProofs.Runtime.AbstractMemberDelegationShape
end
