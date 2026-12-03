namespace ParserProofs.ThrownChannelPlan

inductive Plan where
  | missingSlot
  | storeResult
  | storeCopyTarget
  | branchOnNonzero
  deriving DecidableEq

def plan (hasSlot hasResult hasCopyTarget : Bool) : Plan :=
  if !hasSlot then .missingSlot
  else if !hasResult then .branchOnNonzero
  else if hasCopyTarget then .storeCopyTarget
  else .storeResult

theorem missing_slot_iff (hasSlot hasResult hasCopyTarget : Bool) :
    plan hasSlot hasResult hasCopyTarget = .missingSlot ↔ hasSlot = false := by
  cases hasSlot <;> cases hasResult <;> cases hasCopyTarget <;> decide

theorem store_result_iff (hasSlot hasResult hasCopyTarget : Bool) :
    plan hasSlot hasResult hasCopyTarget = .storeResult ↔
      hasSlot = true ∧ hasResult = true ∧ hasCopyTarget = false := by
  cases hasSlot <;> cases hasResult <;> cases hasCopyTarget <;> decide

theorem store_copy_target_iff (hasSlot hasResult hasCopyTarget : Bool) :
    plan hasSlot hasResult hasCopyTarget = .storeCopyTarget ↔
      hasSlot = true ∧ hasResult = true ∧ hasCopyTarget = true := by
  cases hasSlot <;> cases hasResult <;> cases hasCopyTarget <;> decide

theorem branch_iff (hasSlot hasResult hasCopyTarget : Bool) :
    plan hasSlot hasResult hasCopyTarget = .branchOnNonzero ↔
      hasSlot = true ∧ hasResult = false := by
  cases hasSlot <;> cases hasResult <;> cases hasCopyTarget <;> decide

inductive Edge where
  | normal
  | thrown
  deriving DecidableEq

/-- The operand is the raw word loaded from the throw slot. -/
def outgoingEdge (route : Plan) (thrownWord : UInt64) : Option Edge :=
  match route with
  | .branchOnNonzero => some (if thrownWord = 0 then .normal else .thrown)
  | _ => none

theorem normal_edge_iff (route : Plan) (thrownWord : UInt64) :
    outgoingEdge route thrownWord = some .normal ↔
      route = .branchOnNonzero ∧ thrownWord = 0 := by
  cases route <;> by_cases h : thrownWord = 0 <;> simp [outgoingEdge, h]

theorem thrown_edge_iff (route : Plan) (thrownWord : UInt64) :
    outgoingEdge route thrownWord = some .thrown ↔
      route = .branchOnNonzero ∧ thrownWord ≠ 0 := by
  cases route <;> by_cases h : thrownWord = 0 <;> simp [outgoingEdge, h]

end ParserProofs.ThrownChannelPlan
