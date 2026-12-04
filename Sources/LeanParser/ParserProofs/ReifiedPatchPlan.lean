set_option warningAsError true

namespace ParserProofs.ReifiedPatchPlan

inductive PatchAction where
  | anewarray
  | checkcast
  | checkcastNotNull
  | safeCastHelper
  | instanceOf
  | isOrNullHelper
  | ldcClass
  | typeOfHelper
  | rejectMissingTypeArgument
  | rejectTypeOfArray
  | rejectTypeOfNullStackMap
  | rejectUnsupportedForm
  | rejectUnsupportedClassType
  deriving DecidableEq, Repr

structure PatchInput where
  operation : UInt8
  placeholderOpcode : UInt8
  dimensions : UInt8
  hasTypeArgument : Bool
  typeNullable : Bool
  markerNullable : Bool
  classCheckSupported : Bool
  stackMapHasNull : Bool
  deriving DecidableEq, Repr

def nullable (input : PatchInput) : Bool :=
  input.markerNullable || (input.dimensions == 0 && input.typeNullable)

/-- Classpath reified marker replacement decision. The type-classification
    bits are inputs extracted by Swift; operation/opcode dispatch, array and
    null stack-map constraints, cast/safe-cast distinction, and helper choice
    are decided here. -/
def decide (input : PatchInput) : PatchAction :=
  if !input.hasTypeArgument then
    .rejectMissingTypeArgument
  else if input.operation == 6 && input.placeholderOpcode == 0x01 then
    if input.dimensions != 0 then .rejectTypeOfArray
    else if input.stackMapHasNull then .rejectTypeOfNullStackMap
    else .typeOfHelper
  else if !input.classCheckSupported then
    .rejectUnsupportedClassType
  else if input.operation == 0 && input.placeholderOpcode == 0xBD then
    .anewarray
  else if input.operation == 1 && input.placeholderOpcode == 0xC0 then
    if nullable input then .checkcast else .checkcastNotNull
  else if input.operation == 2 && input.placeholderOpcode == 0xC0 then
    .safeCastHelper
  else if input.operation == 3 && input.placeholderOpcode == 0xC1 then
    if nullable input then .isOrNullHelper else .instanceOf
  else if input.operation == 4 && (input.placeholderOpcode == 0x12 || input.placeholderOpcode == 0x13) then
    .ldcClass
  else
    .rejectUnsupportedForm

theorem same_checkcast_opcode_distinguishes_cast_and_safe_cast (nullableType marker : Bool) :
    decide ⟨1, 0xC0, 0, true, nullableType, marker, true, false⟩ ≠
      decide ⟨2, 0xC0, 0, true, nullableType, marker, true, false⟩ := by
  cases nullableType <;> cases marker <;> native_decide

theorem unsupported_operation_rejected :
    decide ⟨5, 0xC0, 0, true, false, false, true, false⟩ = .rejectUnsupportedForm := by
  native_decide

theorem typeOf_preserves_array_and_null_stack_rejections :
    decide ⟨6, 0x01, 1, true, false, false, true, false⟩ = .rejectTypeOfArray ∧
    decide ⟨6, 0x01, 0, true, false, false, true, true⟩ = .rejectTypeOfNullStackMap := by
  native_decide

end ParserProofs.ReifiedPatchPlan
