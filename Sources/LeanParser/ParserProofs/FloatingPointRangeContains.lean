import ParserProofs.FrontendOperators

namespace ParserProofs.FloatingPointRangeContains

open ParserProofs.BinaryOperators

/-- The membership lowering plan selected for a floating-point range.
    `promoteFloatBounds` keeps a Double operand at Double precision for a
    syntactic Float range literal; stored ranges use the source overload's
    narrowing conversion instead. -/
inductive Plan where
  | none
  | floatDirect
  | truncateValueToFloat
  | doubleDirect
  | promoteFloatBoundsInclusive
  | promoteFloatBoundsExclusive
  deriving DecidableEq, Repr

structure Input where
  hasElementType : Bool
  elementType : UInt64
  valueType : UInt64
  floatType : UInt64
  doubleType : UInt64
  rangeOperator : UInt8
  deriving DecidableEq, Repr

def encodePlan : Plan → UInt8
  | .none => 0
  | .floatDirect => 1
  | .truncateValueToFloat => 2
  | .doubleDirect => 3
  | .promoteFloatBoundsInclusive => 4
  | .promoteFloatBoundsExclusive => 5

def decodePlan : UInt8 → Option Plan
  | 0 => some .none
  | 1 => some .floatDirect
  | 2 => some .truncateValueToFloat
  | 3 => some .doubleDirect
  | 4 => some .promoteFloatBoundsInclusive
  | 5 => some .promoteFloatBoundsExclusive
  | _ => none

def rangeToCode : UInt8 := UInt8.ofNat (operatorCode .rangeTo)
def rangeUntilCode : UInt8 := UInt8.ofNat (operatorCode .rangeUntil)

def plan (input : Input) : Plan :=
  if !input.hasElementType then
    .none
  else if input.elementType == input.floatType then
    if input.valueType == input.floatType then
      .floatDirect
    else if input.valueType == input.doubleType then
      if input.rangeOperator == rangeToCode then
        .promoteFloatBoundsInclusive
      else if input.rangeOperator == rangeUntilCode then
        .promoteFloatBoundsExclusive
      else
        .truncateValueToFloat
    else
      .none
  else if input.elementType == input.doubleType then
    if input.valueType == input.doubleType || input.valueType == input.floatType then
      .doubleDirect
    else
      .none
  else
    .none

theorem decode_encode_plan (result : Plan) :
    decodePlan (encodePlan result) = some result := by
  cases result <;> rfl

theorem missing_element_type_has_no_plan (input : Input)
    (h : input.hasElementType = false) :
    plan input = .none := by
  simp [plan, h]

theorem float_range_with_float_value_is_direct (input : Input)
    (present : input.hasElementType = true)
    (element : input.elementType = input.floatType)
    (value : input.valueType = input.floatType) :
    plan input = .floatDirect := by
  simp [plan, present, element, value]

theorem float_range_with_other_value_has_no_plan (input : Input)
    (present : input.hasElementType = true)
    (element : input.elementType = input.floatType)
    (notFloat : input.valueType ≠ input.floatType)
    (notDouble : input.valueType ≠ input.doubleType) :
    plan input = .none := by
  simp [plan, present, element, notFloat, notDouble]

theorem direct_float_range_to_promotes_bounds_inclusively (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.floatType)
    (value : input.valueType = input.doubleType)
    (op : input.rangeOperator = rangeToCode) :
    plan input = .promoteFloatBoundsInclusive := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, value, op, distinctReverse]

theorem direct_float_range_until_promotes_bounds_exclusively (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.floatType)
    (value : input.valueType = input.doubleType)
    (op : input.rangeOperator = rangeUntilCode) :
    plan input = .promoteFloatBoundsExclusive := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, value, op, rangeToCode, rangeUntilCode, operatorCode, distinctReverse]

theorem stored_float_range_truncates_double_value (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.floatType)
    (value : input.valueType = input.doubleType)
    (notRangeTo : input.rangeOperator ≠ rangeToCode)
    (notRangeUntil : input.rangeOperator ≠ rangeUntilCode) :
    plan input = .truncateValueToFloat := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, value, notRangeTo, notRangeUntil, distinctReverse]

theorem double_range_with_double_value_is_direct (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.doubleType)
    (value : input.valueType = input.doubleType) :
    plan input = .doubleDirect := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, value, distinctReverse]

theorem double_range_widens_float_value (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.doubleType)
    (value : input.valueType = input.floatType) :
    plan input = .doubleDirect := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, value, distinctReverse]

theorem double_range_with_other_value_has_no_plan (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.doubleType)
    (notFloat : input.valueType ≠ input.floatType)
    (notDouble : input.valueType ≠ input.doubleType) :
    plan input = .none := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, notFloat, notDouble, distinctReverse]

theorem non_floating_element_type_has_no_plan (input : Input)
    (present : input.hasElementType = true)
    (notFloat : input.elementType ≠ input.floatType)
    (notDouble : input.elementType ≠ input.doubleType) :
    plan input = .none := by
  simp [plan, present, notFloat, notDouble]

theorem canonical_decision_matrix :
    plan ⟨true, 10, 10, 10, 11, 0⟩ = .floatDirect ∧
    plan ⟨true, 10, 11, 10, 11, UInt8.ofNat (operatorCode .rangeTo)⟩ = .promoteFloatBoundsInclusive ∧
    plan ⟨true, 10, 11, 10, 11, UInt8.ofNat (operatorCode .rangeUntil)⟩ = .promoteFloatBoundsExclusive ∧
    plan ⟨true, 10, 11, 10, 11, 0⟩ = .truncateValueToFloat ∧
    plan ⟨true, 11, 11, 10, 11, 0⟩ = .doubleDirect ∧
    plan ⟨true, 11, 10, 10, 11, 0⟩ = .doubleDirect ∧
    plan ⟨true, 12, 10, 10, 11, 0⟩ = .none ∧
    plan ⟨false, 10, 10, 10, 11, 0⟩ = .none := by
  native_decide

end ParserProofs.FloatingPointRangeContains
