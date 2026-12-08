/-
Record-shaped GC root frame slot assignment for the generated scan binding.
Input words are the parameter targets followed by the expression targets,
split by the fixed parameterCount. Output: the assignment words
(target << 32 | slot) in order — parameters then expressions —
in the trailing array.
-/
import ParserProofs.GCRootFramePlan

namespace ParserProofs.Runtime.GCRootFramePlan

structure Input where
  words : Array UInt64
  parameterCount : UInt64
  expressionCount : UInt64

structure Result where
  assignments : Array UInt64

private def encodeAssignment (target : UInt64) (slot : Nat) : UInt64 :=
  ((target &&& 0xFFFFFFFF) <<< 32) ||| slot.toUInt64

-- @describe word
def run (input : Input) : Result :=
  let parameterCount := input.parameterCount.toNat
  let expressionCount := input.expressionCount.toNat
  let parameters := input.words.extract 0 parameterCount
  let expressions := input.words.extract parameterCount (parameterCount + expressionCount)
  let parameterAssignments := (List.range parameterCount).map fun ordinal =>
    encodeAssignment (parameters.getD ordinal 0) (ParserProofs.GCRootFramePlan.parameterSlot ordinal)
  let expressionAssignments := (List.range expressionCount).map fun ordinal =>
    encodeAssignment (expressions.getD ordinal 0) (ParserProofs.GCRootFramePlan.expressionSlot parameterCount ordinal)
  ⟨(parameterAssignments ++ expressionAssignments).toArray⟩

end ParserProofs.Runtime.GCRootFramePlan
