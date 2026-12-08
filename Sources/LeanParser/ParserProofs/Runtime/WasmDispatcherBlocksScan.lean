import ParserProofs.WasmDispatcherBlocks

namespace ParserProofs.Runtime.WasmDispatcherBlocksScan

open ParserProofs.ControlFlowBlocks

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

/-
Input rows are (kind, label), where kind is 0 for plain instructions, 1 for labels,
and 2 for instructions that end a block. Output starts with the block count,
followed by half-open (start, end) rows and then (label, block index) rows.
-/
-- @describe word
def run (input : Input) : Result := Id.run do
  if input.words.size % 2 != 0 then return ⟨#[]⟩
  let mut instructions : Array FlowInstruction := #[]
  for index in [:input.words.size / 2] do
    let kind := match input.words[index * 2]! with
      | 1 => FlowKind.label
      | 2 => FlowKind.terminal
      | _ => FlowKind.other
    instructions := instructions.push ⟨kind, input.words[index * 2 + 1]!.toNat⟩
  let plan := ParserProofs.WasmDispatcherBlocks.plan instructions
  let mut output := #[UInt64.ofNat plan.blocks.size]
  for (start, stop) in plan.blocks do
    output := (output.push (UInt64.ofNat start)).push (UInt64.ofNat stop)
  for (label, block) in plan.labels do
    output := (output.push (UInt64.ofNat label)).push (UInt64.ofNat block)
  return ⟨output⟩

end ParserProofs.Runtime.WasmDispatcherBlocksScan
