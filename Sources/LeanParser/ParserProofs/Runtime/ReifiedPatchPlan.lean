/-
Record-shaped reified patch decision for the generated scalar binding.
-/
import ParserProofs.ReifiedPatchPlan

namespace ParserProofs.Runtime.ReifiedPatchPlan

open ParserProofs.ReifiedPatchPlan

structure DecisionInput where
  operation : UInt8
  placeholderOpcode : UInt8
  dimensions : UInt8
  hasTypeArgument : UInt8
  typeNullable : UInt8
  markerNullable : UInt8
  classCheckSupported : UInt8
  stackMapHasNull : UInt8

structure DecisionResult where
  action : UInt8

def actionCode : PatchAction → UInt8
  | .anewarray => 0
  | .checkcast => 1
  | .checkcastNotNull => 2
  | .safeCastHelper => 3
  | .instanceOf => 4
  | .isOrNullHelper => 5
  | .ldcClass => 6
  | .typeOfHelper => 7
  | .rejectMissingTypeArgument => 8
  | .rejectTypeOfArray => 9
  | .rejectTypeOfNullStackMap => 10
  | .rejectUnsupportedForm => 11
  | .rejectUnsupportedClassType => 12

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  ⟨actionCode (decide ⟨input.operation, input.placeholderOpcode, input.dimensions,
    input.hasTypeArgument != 0, input.typeNullable != 0, input.markerNullable != 0,
    input.classCheckSupported != 0, input.stackMapHasNull != 0⟩)⟩

end ParserProofs.Runtime.ReifiedPatchPlan
