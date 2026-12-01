import ParserProofs.ControlFlowBlocks

set_option warningAsError true

namespace ParserProofs.Runtime.ControlFlowBlocksFFI

@[extern "kswiftk_lean_control_flow_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_control_flow_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

def natAt (values : List UInt64) (index : Nat) : Nat :=
  (inputAt values index).toNat

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def kindFromNat (kind : Nat) : ParserProofs.ControlFlowBlocks.FlowKind :=
  match kind with
  | 1 => .label
  | 2 => .jump
  | 3 => .conditionalJump
  | 4 => .terminal
  | _ => .other

def instructionAt (values : List UInt64) (index : Nat) : ParserProofs.ControlFlowBlocks.FlowInstruction :=
  {
    kind := kindFromNat (natAt values (1 + index * 2))
    target := natAt values (2 + index * 2)
  }

def edgeWords (edges : List (Nat × Nat)) : List UInt64 :=
  edges.foldl (fun words edge => words ++ [UInt64.ofNat edge.1, UInt64.ofNat edge.2]) []

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 1 then
    return (18446744073709551615 : UInt64)
  let instructionCount := natAt values 0
  if inputCount.toNat != 1 + instructionCount * 2 then
    return (18446744073709551615 : UInt64)
  if (List.range instructionCount).any (fun index => natAt values (1 + index * 2) > 4) then
    return (18446744073709551615 : UInt64)
  let instructions := (List.range instructionCount).map (instructionAt values)
  let assignments := ParserProofs.ControlFlowBlocks.blockAssignments instructions
  let edges := ParserProofs.ControlFlowBlocks.controlFlowEdges instructions
  let totalBlocks := ParserProofs.ControlFlowBlocks.blockCount assignments
  let assignmentWords := assignments.map UInt64.ofNat
  writeAll context (
    [UInt64.ofNat totalBlocks, UInt64.ofNat edges.length] ++ assignmentWords ++ edgeWords edges
  )

@[export kswiftk_lean_control_flow_blocks_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.ControlFlowBlocksFFI
