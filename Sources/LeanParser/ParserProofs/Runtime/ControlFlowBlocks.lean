/-
Record-shaped control flow block assignment scan for the generated scan binding.
-/
import Std.Data.HashMap
import ParserProofs.ControlFlowBlocks

set_option warningAsError true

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

-- @describe word
def run (input : Input) : Result := Id.run do
  if input.words.size < 1 then
    return ⟨#[0, 0]⟩
  let n := natAt input.words 0
  if input.words.size != 1 + n * 2 then
    return ⟨#[0, 0]⟩
  if n == 0 then
    return ⟨#[0, 0]⟩

  let mut labelMap : Std.HashMap Nat Nat := {}
  for i in [0:n] do
    let kind := natAt input.words (1 + i * 2)
    if kind == 1 then
      let target := natAt input.words (2 + i * 2)
      labelMap := labelMap.insert target i

  let mut marks : Array Bool := Array.replicate n false
  marks := marks.set! 0 true
  for i in [0:n] do
    let kind := natAt input.words (1 + i * 2)
    let target := natAt input.words (2 + i * 2)
    if kind == 1 then
      marks := marks.set! i true
    if kind == 2 || kind == 3 then
      if let some targetIdx := labelMap[target]? then
        if targetIdx < n then
          marks := marks.set! targetIdx true
    if kind == 2 || kind == 3 || kind == 4 then
      if i + 1 < n then
        marks := marks.set! (i + 1) true

  let mut assignments : Array Nat := Array.mkEmpty n
  let mut current : Nat := 0
  for i in [0:n] do
    let assigned :=
      if i == 0 then 0
      else if marks[i]! then current + 1
      else current
    assignments := assignments.push assigned
    current := assigned

  let totalBlocks := current + 1

  let mut edgeSrc : Array UInt64 := #[]
  let mut edgeDst : Array UInt64 := #[]
  for i in [0:n] do
    let block := assignments[i]!
    let isEnd := (i + 1 == n) || (assignments[i + 1]! != block)
    if isEnd then
      let kind := natAt input.words (1 + i * 2)
      let target := natAt input.words (2 + i * 2)
      if kind == 2 then
        if let some targetIdx := labelMap[target]? then
          if targetIdx < n then
            edgeSrc := edgeSrc.push (UInt64.ofNat block)
            edgeDst := edgeDst.push (UInt64.ofNat assignments[targetIdx]!)
      else if kind == 3 then
        let mut hasTarget := false
        let mut targetBlock : Nat := 0
        if let some targetIdx := labelMap[target]? then
          if targetIdx < n then
            hasTarget := true
            targetBlock := assignments[targetIdx]!
            edgeSrc := edgeSrc.push (UInt64.ofNat block)
            edgeDst := edgeDst.push (UInt64.ofNat targetBlock)
        if block + 1 < totalBlocks then
          if !hasTarget || targetBlock != block + 1 then
            edgeSrc := edgeSrc.push (UInt64.ofNat block)
            edgeDst := edgeDst.push (UInt64.ofNat (block + 1))
      else if kind == 4 then
        pure ()
      else
        if block + 1 < totalBlocks then
          edgeSrc := edgeSrc.push (UInt64.ofNat block)
          edgeDst := edgeDst.push (UInt64.ofNat (block + 1))

  let edgeCount := edgeSrc.size
  let mut out : Array UInt64 := Array.mkEmpty (2 + n + edgeCount * 2)
  out := out.push (UInt64.ofNat totalBlocks)
  out := out.push (UInt64.ofNat edgeCount)
  for a in assignments do
    out := out.push (UInt64.ofNat a)
  for i in [0:edgeCount] do
    out := out.push edgeSrc[i]!
    out := out.push edgeDst[i]!
  return ⟨out⟩

end ParserProofs.Runtime.ControlFlowBlocks
