import Std.Data.HashSet
import ParserProofs.FrontendControlFlow

namespace ParserProofs.WasmDispatcherBlocks

open ControlFlowBlocks

structure Plan where
  blocks : Array (Nat × Nat)
  labels : Array (Nat × Nat)

private def closeBlock (blocks : Array (Nat × Nat)) (start stop : Nat) :
    Array (Nat × Nat) :=
  if start < stop then blocks.push (start, stop) else blocks

def plan (instructions : Array FlowInstruction) : Plan := Id.run do
  let mut blocks := #[]
  let mut labels := #[]
  let mut seen : Std.HashSet Nat := {}
  let mut start := 0
  let mut previous := FlowKind.terminal
  let mut index := 0
  for instruction in instructions do
    if isLeader previous instruction.kind then
      blocks := closeBlock blocks start index
      start := index
    if startsBlock instruction.kind && !seen.contains instruction.target then
      labels := labels.push (instruction.target, blocks.size)
      seen := seen.insert instruction.target
    previous := instruction.kind
    index := index + 1
  return ⟨closeBlock blocks start instructions.size, labels⟩

theorem closeBlock_final_end (blocks : Array (Nat × Nat)) {start stop : Nat}
    (nonempty : start < stop) :
    (closeBlock blocks start stop).back? = some (start, stop) := by
  simp [closeBlock, nonempty]

end ParserProofs.WasmDispatcherBlocks
