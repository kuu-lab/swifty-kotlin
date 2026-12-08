/-
Record-shaped GlbDecision decision for the generated scalar binding.
-/
import ParserProofs.GlbDecision

namespace ParserProofs.Runtime.GlbDecision

structure DecisionInput where
  isEmpty : UInt8
  allEqual : UInt8
  containsNothing : UInt8
  containsNullableNothing : UInt8
  nullableNothingSubsumesAll : UInt8

structure DecisionResult where
  tag : UInt8

private def isValid (tag : UInt8) : Bool := tag != 0

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  match ParserProofs.glbSelect (isValid input.isEmpty) (isValid input.allEqual) (isValid input.containsNothing) (isValid input.containsNullableNothing) (isValid input.nullableNothingSubsumesAll) with
  | .errorType => ⟨0⟩
  | .singleType => ⟨1⟩
  | .nullableNothing => ⟨2⟩
  | .nothing => ⟨3⟩
  | .intersection => ⟨4⟩

end ParserProofs.Runtime.GlbDecision
