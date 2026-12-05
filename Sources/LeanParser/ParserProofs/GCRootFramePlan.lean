import Std.Data.HashSet.Basic

set_option warningAsError true

namespace ParserProofs.GCRootFramePlan

private def validFieldCount (kind count : Nat) : Bool :=
  match kind with
  | 0 | 1 | 2 | 3 | 4 | 18 | 22 | 24 | 25 | 26 | 27 => count == 0
  | 5 | 17 => count == 2
  | 6 | 14 | 15 | 16 | 19 | 21 | 23 => count == 1
  | 7 => count == 3
  | 8 | 9 | 13 => count == 2
  | 10 => true
  | 11 => count >= 1
  | 12 => count == 1
  | 20 => count <= 1
  | _ => false

structure ExpressionSet where
  ordered : Array UInt32 := #[]
  membership : Std.HashSet UInt32 := {}

def emptyExpressionSet : ExpressionSet := {}

def acceptsInstruction (kind : UInt32) (fieldCount : Nat) : Bool :=
  validFieldCount kind.toNat fieldCount

def addEligibleExpression (expressions : ExpressionSet) (field : UInt64) : ExpressionSet :=
  if (field &&& 0x8000000000000000) == 0 then expressions else
  let expressionID := field.toUInt32
  if expressions.membership.contains expressionID then expressions else
  { ordered := expressions.ordered.push expressionID,
    membership := expressions.membership.insert expressionID }

private def signedExpressionOrderKey (expressionID : UInt32) : Nat :=
  let bits := expressionID.toNat
  if bits < 2147483648 then bits + 2147483648 else bits - 2147483648

def sortedExpressions (expressions : ExpressionSet) : Array UInt32 :=
  expressions.ordered.qsort fun left right =>
    signedExpressionOrderKey left < signedExpressionOrderKey right

def parameterSlot (ordinal : Nat) : Nat :=
  ordinal

def expressionSlot (parameterCount ordinal : Nat) : Nat :=
  parameterCount + ordinal

def slotCount (parameterCount expressionCount : Nat) : Nat :=
  parameterCount + expressionCount

theorem parameterSlotInjective {left right : Nat}
    (same : parameterSlot left = parameterSlot right) : left = right := by
  simpa [parameterSlot] using same

theorem expressionSlotInjective {parameterCount left right : Nat}
    (same : expressionSlot parameterCount left = expressionSlot parameterCount right) :
    left = right := by
  unfold expressionSlot at same
  omega

theorem parameterSlotsPreserveOrder {left right : Nat}
    (before : left < right) : parameterSlot left < parameterSlot right := by
  simpa [parameterSlot] using before

theorem expressionSlotsPreserveOrder (parameterCount : Nat) {left right : Nat}
    (before : left < right) :
    expressionSlot parameterCount left < expressionSlot parameterCount right := by
  unfold expressionSlot
  omega

theorem parameterSlotPrecedesExpressionSlot {parameterCount parameterOrdinal expressionOrdinal : Nat}
    (isParameter : parameterOrdinal < parameterCount) :
    parameterSlot parameterOrdinal < expressionSlot parameterCount expressionOrdinal := by
  unfold parameterSlot expressionSlot
  omega

theorem parameterAndExpressionSlotsDisjoint {parameterCount parameterOrdinal expressionOrdinal : Nat}
    (isParameter : parameterOrdinal < parameterCount) :
    parameterSlot parameterOrdinal ≠ expressionSlot parameterCount expressionOrdinal := by
  have before := parameterSlotPrecedesExpressionSlot (parameterCount := parameterCount)
    (parameterOrdinal := parameterOrdinal) (expressionOrdinal := expressionOrdinal) isParameter
  omega

theorem slotCoverage {slot parameterCount expressionCount : Nat}
    (inside : slot < slotCount parameterCount expressionCount) :
    (slot < parameterCount ∧ parameterSlot slot = slot) ∨
      (slot - parameterCount < expressionCount ∧
        expressionSlot parameterCount (slot - parameterCount) = slot) := by
  unfold slotCount at inside
  unfold parameterSlot expressionSlot
  by_cases isParameter : slot < parameterCount
  · exact Or.inl ⟨isParameter, rfl⟩
  · right
    omega

end ParserProofs.GCRootFramePlan
