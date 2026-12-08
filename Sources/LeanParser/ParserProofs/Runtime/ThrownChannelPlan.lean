/-
Record-shaped thrown channel slot plan for the generated scalar binding.
-/
import ParserProofs.ThrownChannelPlan

namespace ParserProofs.Runtime.ThrownChannelPlan

open ParserProofs.ThrownChannelPlan

structure Input where
  hasSlot : UInt8
  hasResult : UInt8
  hasCopyTarget : UInt8

structure Result where
  planCode : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨match plan (input.hasSlot != 0) (input.hasResult != 0) (input.hasCopyTarget != 0) with
  | .missingSlot => 0
  | .storeResult => 1
  | .storeCopyTarget => 2
  | .branchOnNonzero => 3⟩

end ParserProofs.Runtime.ThrownChannelPlan
