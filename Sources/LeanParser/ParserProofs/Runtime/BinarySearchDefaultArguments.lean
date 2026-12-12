namespace ParserProofs.Runtime.BinarySearchDefaultArguments

structure Input where
  defaultMask : UInt64
  argumentCount : UInt64
  comparatorOverload : UInt8
  lastLabelIsToIndex : UInt8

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
  tag : UInt8

def plan (input : Input) : Plan :=
  if input.comparatorOverload = 0 then .keepSource
  else if input.defaultMask = 0 then
    if input.argumentCount ≤ 3 then .appendBounds
    else if input.argumentCount = 4 then
      if input.lastLabelIsToIndex ≠ 0 then .insertZero else .appendSize
    else .keepSource
  else
    let needsZero := input.defaultMask &&& 4 ≠ 0 ∧ input.argumentCount > 3
    let needsSize := input.defaultMask &&& 8 ≠ 0 ∧ input.argumentCount > 4
    if needsZero then
      if needsSize then .replaceBounds else .replaceFromIndex
    else if needsSize then .replaceToIndex
    else .keepSource

theorem keepsNonComparatorArguments (input : Input) (h : input.comparatorOverload = 0) :
    plan input = .keepSource := by
  simp [plan, h]

theorem editsHaveArgumentSlots (input : Input) :
    match plan input with
    | .insertZero | .replaceFromIndex => input.argumentCount > 3
    | .replaceToIndex | .replaceBounds => input.argumentCount > 4
    | _ => True := by
  by_cases comparator : input.comparatorOverload = 0
  · simp [plan, comparator]
  by_cases mask : input.defaultMask = 0
  · by_cases short : input.argumentCount ≤ 3
    · simp [plan, comparator, mask, short]
    by_cases singleBound : input.argumentCount = 4
    · by_cases label : input.lastLabelIsToIndex = 0 <;>
        simp [plan, comparator, mask, short, singleBound, label]
    · simp [plan, comparator, mask, short, singleBound]
  · rw [plan, ite_eq_right comparator, ite_eq_right mask]
    dsimp only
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
  match plan input with
  | .keepSource => ⟨0⟩
  | .appendBounds => ⟨1⟩
  | .insertZero => ⟨2⟩
  | .appendSize => ⟨3⟩
  | .replaceFromIndex => ⟨4⟩
  | .replaceToIndex => ⟨5⟩
  | .replaceBounds => ⟨6⟩

end ParserProofs.Runtime.BinarySearchDefaultArguments
