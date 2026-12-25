import Std.Data.HashSet.Basic
import BackendProofs.NativeObjectEmissionPlans

set_option warningAsError true

namespace ParserProofs.Runtime.NativeSourceLocationPlanScan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  plan : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def positionAt (words : Array UInt64) (index : Nat) : Option ParserProofs.NativeSourceLocationPlan.SourcePosition :=
  if wordAt words index == 0 then none else
  some {
    file := wordAt words (index + 1)
    offset := wordAt words (index + 2)
  }

private def positionCode : ParserProofs.NativeSourceLocationPlan.PositionChoice → UInt64
  | .none => 0
  | .function => 1
  | .instruction => 2

private def fileCode : ParserProofs.NativeSourceLocationPlan.FileChoice → UInt64
  | .defaultFile => 0
  | .function => 1
  | .instruction => 2

private def encodeInstruction
    (words : Array UInt64)
    (instruction : ParserProofs.NativeSourceLocationPlan.InstructionPlan) : Array UInt64 :=
  words
    |>.push (positionCode instruction.debugPosition)
    |>.push (positionCode instruction.localVariablePosition)
    |>.push (positionCode instruction.runtimeStackTracePosition)
    |>.push (fileCode instruction.localVariableFile)

-- @describe word
def run (input : Input) : Result :=
  let words := input.words
  if words.size < 7 then ⟨0, #[]⟩ else
  let bodyCount := (wordAt words 4).toNat
  let positionCount := (wordAt words 5).toNat
  let debugFileCount := (wordAt words 6).toNat
  let positionStart := 7 + debugFileCount
  if words.size != positionStart + 3 * positionCount then ⟨0, #[]⟩ else
  let sourceManagerAvailable := wordAt words 0 != 0
  let functionRange := positionAt words 1
  let debugFileIDs : Std.HashSet UInt64 :=
    (Array.range debugFileCount).foldl (fun ids index => ids.insert (wordAt words (7 + index))) {}
  let instructionRanges := (Array.range positionCount).map fun index =>
    positionAt words (positionStart + 3 * index)
  let decision := ParserProofs.NativeSourceLocationPlan.plan {
    bodyCount := bodyCount
    sourceManagerAvailable := sourceManagerAvailable
    functionRange := functionRange
    instructionRanges := instructionRanges
    debugFileIDs := debugFileIDs
  }
  let output := decision.instructions.foldl encodeInstruction #[]
  let output := #[positionCode decision.functionPosition, fileCode decision.functionFile] ++ output
  ⟨1, output⟩

end ParserProofs.Runtime.NativeSourceLocationPlanScan
