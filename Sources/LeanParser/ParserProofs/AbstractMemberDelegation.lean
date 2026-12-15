namespace ParserProofs.AbstractMemberDelegation

structure MemberShape where
  name : UInt32
  kind : UInt8
  parameterCount : UInt64
  hasExtensionReceiver : Bool
  isSuspend : Bool
  isMutable : Bool

def shapeMatches (provided required : MemberShape) : Bool :=
  provided.name == required.name &&
  provided.kind == required.kind &&
  provided.parameterCount == required.parameterCount &&
  provided.hasExtensionReceiver == required.hasExtensionReceiver &&
  provided.isSuspend == required.isSuspend &&
  (provided.isMutable || !required.isMutable)

inductive ResultMatch where
  | reject
  | accept
  | checkSubtype
  deriving DecidableEq

def resultMatch (resultsEqual requiredMutable hasTypeParameters : Bool) : ResultMatch :=
  if resultsEqual then .accept
  else if requiredMutable || hasTypeParameters then .reject
  else .checkSubtype

theorem shapeMatches_iff (provided required : MemberShape) :
    shapeMatches provided required = true ↔
      provided.name = required.name ∧ provided.kind = required.kind ∧
      provided.parameterCount = required.parameterCount ∧
      provided.hasExtensionReceiver = required.hasExtensionReceiver ∧
      provided.isSuspend = required.isSuspend ∧
      (provided.isMutable = true ∨ required.isMutable = false) := by
  simp [shapeMatches, Bool.and_eq_true, and_assoc]

theorem identicalResultsAccepted (requiredMutable hasTypeParameters : Bool) :
    resultMatch true requiredMutable hasTypeParameters = .accept := rfl

theorem checkSubtype_iff (resultsEqual requiredMutable hasTypeParameters : Bool) :
    resultMatch resultsEqual requiredMutable hasTypeParameters = .checkSubtype ↔
      resultsEqual = false ∧ requiredMutable = false ∧ hasTypeParameters = false := by
  cases resultsEqual <;> cases requiredMutable <;> cases hasTypeParameters <;>
    decide

end ParserProofs.AbstractMemberDelegation
