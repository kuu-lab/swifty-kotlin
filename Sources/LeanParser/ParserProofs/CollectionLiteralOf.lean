set_option warningAsError true

namespace ParserProofs.CollectionLiteralOf

def invalidDeclarationSite (isCompanionMember : Bool) : Bool :=
  !isCompanionMember

structure Member where
  hasOfName : Bool
  hasOperator : Bool
  hasVararg : Bool

def Member.isCandidate (member : Member) : Bool :=
  member.hasOfName && member.hasOperator

def diagnosticTargets (members : List Member) : List Nat :=
  if members.any (fun member => member.isCandidate && member.hasVararg) then
    []
  else
    members.zipIdx.filterMap fun (member, index) =>
      if member.isCandidate then some index else none

theorem diagnostics_suppressed_by_vararg_candidate (members : List Member)
    (hasVararg : members.any (fun member => member.isCandidate && member.hasVararg) = true) :
    diagnosticTargets members = [] := by
  simp [diagnosticTargets, hasVararg]

theorem diagnostics_follow_candidate_order (members : List Member)
    (noVararg : members.any (fun member => member.isCandidate && member.hasVararg) = false) :
    diagnosticTargets members =
      (members.zipIdx.filter fun (member, _) => member.isCandidate).map Prod.snd := by
  simp only [diagnosticTargets, noVararg, Bool.false_eq_true, ite_false]
  generalize members.zipIdx = indexed
  induction indexed with
  | nil => rfl
  | cons pair rest ih =>
    cases pair with
    | mk member index =>
      cases h : member.isCandidate <;> simp [h, ih]

end ParserProofs.CollectionLiteralOf
