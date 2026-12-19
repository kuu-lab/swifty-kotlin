import ParserProofs.AbstractMemberDelegation

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.AbstractMemberDelegationResult

open ParserProofs.AbstractMemberDelegation

structure Input where
  resultsEqual : Bool
  requiredMutable : Bool
  hasTypeParameters : Bool

structure Result where
  matchPlan : ResultMatch

-- @describe scalar ParserProofs.Runtime.AbstractMemberDelegationResult.run
def run (input : Input) : Result :=
  ⟨resultMatch input.resultsEqual input.requiredMutable input.hasTypeParameters⟩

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
  providedHasExtensionReceiver : Bool
  requiredHasExtensionReceiver : Bool
  providedSuspend : Bool
  requiredSuspend : Bool
  providedMutable : Bool
  requiredMutable : Bool

structure Result where
  eligible : Bool

-- @describe scalar ParserProofs.Runtime.AbstractMemberDelegationShape.run
def run (input : Input) : Result :=
  let provided : MemberShape :=
    ⟨input.providedName, input.providedKind, input.providedParameterCount,
      input.providedHasExtensionReceiver, input.providedSuspend, input.providedMutable⟩
  let required : MemberShape :=
    ⟨input.requiredName, input.requiredKind, input.requiredParameterCount,
      input.requiredHasExtensionReceiver, input.requiredSuspend, input.requiredMutable⟩
  ⟨shapeMatches provided required⟩

end ParserProofs.Runtime.AbstractMemberDelegationShape
end
