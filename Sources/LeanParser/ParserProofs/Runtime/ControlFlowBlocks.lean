/-
Record-shaped control flow block assignment scan for the generated scan binding.
-/
import ParserProofs.ControlFlowBlocks
import Std.Data.HashMap

namespace ParserProofs.Runtime.ControlFlowBlocks

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

private def natAt (values : Array UInt64) (index : Nat) : Nat :=
  (values.getD index 0).toNat

private def kindAt (values : Array UInt64) (index : Nat) : Nat :=
  natAt values (1 + index * 2)

private def targetAt (values : Array UInt64) (index : Nat) : Nat :=
  natAt values (2 + index * 2)

private def endsFallthrough (kind : Nat) : Bool :=
  kind == 2 || kind == 3 || kind == 4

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

/-- Linear-time implementation of the proof-level control-flow scan. Label lookups use
    a hash map and edges are appended directly instead of rebuilding list accumulators. -/
-- @describe word
def run (input : Input) : Result := Id.run do
  if input.words.size < 1 then
    return ⟨#[0, 0]⟩
  let instructionCount := natAt input.words 0
  if input.words.size != 1 + instructionCount * 2 then
    return ⟨#[0, 0]⟩
  if instructionCount == 0 then
    return ⟨#[0, 0]⟩

  let mut labelMap : Std.HashMap Nat Nat := {}
  for index in [0:instructionCount] do
    if kindAt input.words index == 1 then
      labelMap := labelMap.insert (targetAt input.words index) index

  let mut assignments := Array.mkEmpty instructionCount
  let mut current := 0
  for index in [0:instructionCount] do
    let assigned :=
      if index == 0 then 0
      else if kindAt input.words index == 1 || endsFallthrough (kindAt input.words (index - 1)) then current + 1
      else current
    assignments := assignments.push assigned
    current := assigned
  let totalBlocks := current + 1

  let mut edgeSources : Array UInt64 := #[]
  let mut edgeTargets : Array UInt64 := #[]
  for index in [0:instructionCount] do
    let block := assignments.getD index 0
    let isEnd := index + 1 == instructionCount || assignments.getD (index + 1) 0 != block
    if isEnd then
      let kind := kindAt input.words index
      let target := targetAt input.words index
      let targetBlock? : Option Nat := do
        let targetIndex ← labelMap[target]?
        if targetIndex < instructionCount then assignments[targetIndex]? else none
      if kind == 2 then
        if let some targetBlock := targetBlock? then
          edgeSources := edgeSources.push (UInt64.ofNat block)
          edgeTargets := edgeTargets.push (UInt64.ofNat targetBlock)
      else if kind == 3 then
        if let some targetBlock := targetBlock? then
          edgeSources := edgeSources.push (UInt64.ofNat block)
          edgeTargets := edgeTargets.push (UInt64.ofNat targetBlock)
        if block + 1 < totalBlocks then
          if targetBlock? != some (block + 1) then
            edgeSources := edgeSources.push (UInt64.ofNat block)
            edgeTargets := edgeTargets.push (UInt64.ofNat (block + 1))
      else if kind != 4 && block + 1 < totalBlocks then
        edgeSources := edgeSources.push (UInt64.ofNat block)
        edgeTargets := edgeTargets.push (UInt64.ofNat (block + 1))

  let mut output := Array.mkEmpty (2 + instructionCount + edgeSources.size * 2)
  output := output.push (UInt64.ofNat totalBlocks)
  output := output.push (UInt64.ofNat edgeSources.size)
  for assignment in assignments do
    output := output.push (UInt64.ofNat assignment)
  for index in [0:edgeSources.size] do
    output := output.push (edgeSources.getD index 0)
    output := output.push (edgeTargets.getD index 0)
  return ⟨output⟩

end ParserProofs.Runtime.ControlFlowBlocks
