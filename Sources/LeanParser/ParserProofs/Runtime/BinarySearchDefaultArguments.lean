namespace ParserProofs.Runtime.BinarySearchDefaultArguments

structure Input where
  defaultMask : UInt64
  argumentCount : UInt64
  comparatorOverload : Bool
  lastLabelIsToIndex : Bool

inductive Plan where
  | keepSource
  | appendBounds
  | insertZero
  | appendSize
  | replaceFromIndex
  | replaceToIndex
  | replaceBounds
  deriving DecidableEq

structure Result where
  plan : Plan

def plan (input : Input) : Plan :=
  if !input.comparatorOverload then .keepSource
  else if input.defaultMask = 0 then
    if input.argumentCount ≤ 3 then .appendBounds
    else if input.argumentCount = 4 then
      if input.lastLabelIsToIndex then .insertZero else .appendSize
    else .keepSource
  else
    let needsZero := input.defaultMask &&& 4 ≠ 0 ∧ input.argumentCount > 3
    let needsSize := input.defaultMask &&& 8 ≠ 0 ∧ input.argumentCount > 4
    if needsZero then
      if needsSize then .replaceBounds else .replaceFromIndex
    else if needsSize then .replaceToIndex
    else .keepSource

theorem keepsNonComparatorArguments (input : Input) (h : input.comparatorOverload = false) :
    plan input = .keepSource := by
  simp [plan, h]

theorem editsHaveArgumentSlots (input : Input) :
    match plan input with
    | .insertZero | .replaceFromIndex => input.argumentCount > 3
    | .replaceToIndex | .replaceBounds => input.argumentCount > 4
    | _ => True := by
  by_cases comparator : input.comparatorOverload = false
  · simp [plan, comparator]
  have hcomp : input.comparatorOverload = true := by
    cases h : input.comparatorOverload <;> simp_all
  by_cases mask : input.defaultMask = 0
  · by_cases short : input.argumentCount ≤ 3
    · simp [plan, hcomp, mask, short]
    by_cases singleBound : input.argumentCount = 4
    · cases label : input.lastLabelIsToIndex <;>
        simp [plan, hcomp, mask, singleBound, label]
    · simp [plan, hcomp, mask, short, singleBound]
  · rw [plan, hcomp]
    simp only [Bool.not_true, Bool.false_eq_true, ↓reduceIte, mask]
    by_cases zero : input.defaultMask &&& 4 ≠ 0 ∧ input.argumentCount > 3
    · rw [ite_eq_left zero]
      by_cases size : input.defaultMask &&& 8 ≠ 0 ∧ input.argumentCount > 4
      · rw [ite_eq_left size]
        exact size.2
      · rw [ite_eq_right size]
        exact zero.2
    · rw [ite_eq_right zero]
      by_cases size : input.defaultMask &&& 8 ≠ 0 ∧ input.argumentCount > 4
      · rw [ite_eq_left size]
        exact size.2
      · rw [ite_eq_right size]
        trivial

-- @describe scalar
def run (input : Input) : Result :=
  ⟨plan input⟩

end ParserProofs.Runtime.BinarySearchDefaultArguments
