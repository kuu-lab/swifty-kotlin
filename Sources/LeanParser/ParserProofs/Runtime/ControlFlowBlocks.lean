/-
Record-shaped control flow block assignment scan for the generated scan binding.
-/
import ParserProofs.ControlFlowBlocks

namespace ParserProofs.Runtime.ControlFlowBlocks

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

private def natAt (values : Array UInt64) (index : Nat) : Nat :=
  (values.getD index 0).toNat

private def kindFromNat (kind : Nat) : ParserProofs.ControlFlowBlocks.FlowKind :=
  match kind with
  | 1 => .label
  | 2 => .jump
  | 3 => .conditionalJump
  | 4 => .terminal
  | 5 => .blockMarker
  | _ => .other

def instructionAt (values : Array UInt64) (index : Nat) : ParserProofs.ControlFlowBlocks.FlowInstruction :=
  {
    kind := kindFromNat (natAt values (1 + index * 2))
    target := natAt values (2 + index * 2)
  }

private def edgeWords (edges : List (Nat × Nat)) : List UInt64 :=
  edges.foldl (fun words edge => words ++ [UInt64.ofNat edge.1, UInt64.ofNat edge.2]) []

def run (input : Input) : Result :=
  if input.words.size < 1 then
    ⟨#[0, 0]⟩
  else
    let instructionCount := natAt input.words 0
    if input.words.size != 1 + instructionCount * 2 then
      ⟨#[0, 0]⟩
    else
      let instructions := (List.range instructionCount).map (instructionAt input.words)
      let assignments := ParserProofs.ControlFlowBlocks.blockAssignments instructions
      let edges := ParserProofs.ControlFlowBlocks.controlFlowEdges instructions
      let totalBlocks := ParserProofs.ControlFlowBlocks.blockCount assignments
      let assignmentWords := assignments.map UInt64.ofNat
      ⟨([UInt64.ofNat totalBlocks, UInt64.ofNat edges.length] ++ assignmentWords ++ edgeWords edges).toArray⟩

end ParserProofs.Runtime.ControlFlowBlocks
