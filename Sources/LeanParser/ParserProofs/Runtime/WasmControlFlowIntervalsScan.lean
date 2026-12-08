/-
Record-shaped wasm control flow interval scan for the generated word binding.
Input: label count, (label, position) rows, then (target, source) rows.
Output: acceptance flag word first, then (label, open, close, isLoop) rows —
identical to the original ABI's flat layout. Invalid inputs yield valid = 0.
-/
import ParserProofs.WasmControlFlowIntervals

namespace ParserProofs.Runtime.WasmControlFlowIntervalsScan

open ParserProofs.WasmControlFlowIntervals

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

-- @describe word
def run (input : Input) : Result :=
  let values := input.values
  if values.size == 0 then ⟨0, #[]⟩ else
  let labelCount := (inputAt values 0).toNat
  let edgeStart := 1 + 2 * labelCount
  if edgeStart > values.size || (values.size - edgeStart) % 2 != 0 then ⟨0, #[]⟩ else
  let labels := ((List.range labelCount).map fun index =>
    let offset := 1 + 2 * index
    (⟨(inputAt values offset).toUInt32, (inputAt values (offset + 1)).toNat⟩ : LabelPosition))
  let edges := ((List.range ((values.size - edgeStart) / 2)).map fun index =>
    let offset := edgeStart + 2 * index
    (⟨(inputAt values offset).toUInt32, (inputAt values (offset + 1)).toNat⟩ : BranchEdge))
  match plan labels edges with
  | none => ⟨1, #[0]⟩
  | some intervals =>
    let rows := intervals.flatMap fun interval =>
      [interval.label.toUInt64, UInt64.ofNat interval.openAt, UInt64.ofNat interval.closeAt, if interval.isLoop then 1 else 0]
    ⟨1, ([1] ++ rows).toArray⟩

end ParserProofs.Runtime.WasmControlFlowIntervalsScan
