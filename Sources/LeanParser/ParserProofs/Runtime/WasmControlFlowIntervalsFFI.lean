import ParserProofs.WasmControlFlowIntervals

namespace ParserProofs.Runtime.WasmControlFlowIntervalsFFI

open ParserProofs.WasmControlFlowIntervals

@[extern "kswiftk_lean_control_flow_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_control_flow_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

-- Input: label count, (label, position) rows, then (target, source) rows.
-- Output: acceptance flag followed by (label, open, close, isLoop) rows.
@[export kswiftk_lean_wasm_control_flow_intervals_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let count := inputCount.toNat
  if count == 0 then return UInt64.ofNat (2^64 - 1)
  let read (index : Nat) := readInput context (UInt64.ofNat index)
  let labelCount := (read 0).toNat
  let edgeStart := 1 + 2 * labelCount
  if edgeStart > count || (count - edgeStart) % 2 != 0 then
    return UInt64.ofNat (2^64 - 1)
  let mut labels : List LabelPosition := []
  for index in [:labelCount] do
    let offset := 1 + 2 * index
    labels := ⟨(read offset).toUInt32, (read (offset + 1)).toNat⟩ :: labels
  let mut edges : List BranchEdge := []
  for index in [:(count - edgeStart) / 2] do
    let offset := edgeStart + 2 * index
    edges := ⟨(read offset).toUInt32, (read (offset + 1)).toNat⟩ :: edges
  match plan labels.reverse edges with
  | none =>
    writeOutput context 0 0
    return 1
  | some intervals =>
    writeOutput context 0 1
    let mut offset : UInt64 := 1
    for interval in intervals do
      writeOutput context offset interval.label.toUInt64
      writeOutput context (offset + 1) (UInt64.ofNat interval.openAt)
      writeOutput context (offset + 2) (UInt64.ofNat interval.closeAt)
      writeOutput context (offset + 3) (if interval.isLoop then 1 else 0)
      offset := offset + 4
    return offset

end ParserProofs.Runtime.WasmControlFlowIntervalsFFI
