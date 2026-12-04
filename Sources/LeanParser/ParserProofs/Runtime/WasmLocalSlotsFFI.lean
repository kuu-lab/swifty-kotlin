import ParserProofs.WasmLocalSlots

set_option warningAsError true

namespace ParserProofs.Runtime.WasmLocalSlotsFFI

open ParserProofs.WasmLocalSlots

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def readNat (context : USize) (inputCount index : Nat) (label : String) : IO Nat := do
  if index >= inputCount then
    throw (IO.userError s!"Wasm local slots expects {label}")
  return (readInput context (UInt64.ofNat index)).toNat

private def readPairs (context : USize) (inputCount index count : Nat) : IO (List (Nat × Nat) × Nat) := do
  if index > inputCount || count * 2 > inputCount - index then
    throw (IO.userError "Wasm local slots input ended inside a pair list")
  let mut reversed : List (Nat × Nat) := []
  for offset in [:count] do
    let first := (readInput context (UInt64.ofNat (index + offset * 2))).toNat
    let second := (readInput context (UInt64.ofNat (index + offset * 2 + 1))).toNat
    reversed := (first, second) :: reversed
  return (reversed.reverse, index + count * 2)

private def readNats (context : USize) (inputCount index count : Nat) : IO (List Nat × Nat) := do
  if index > inputCount || count > inputCount - index then
    throw (IO.userError "Wasm local slots input ended inside a word list")
  let mut reversed : List Nat := []
  for offset in [:count] do
    reversed := (readInput context (UInt64.ofNat (index + offset))).toNat :: reversed
  return (reversed.reverse, index + count)

/-- Input is `paramCount, bodyCount, reuse`, then counted definition/use
    `(expression, position)` pairs, boundary positions, and counted loop
    `(open, close)` pairs. Output is an assignment count, `(expression, local)`
    pairs, then scratch and next-local values. -/
@[export kswiftk_lean_wasm_local_slots_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  let paramCount ← readNat context total 0 "a parameter count"
  let bodyCount ← readNat context total 1 "a body count"
  let reuseWord ← readNat context total 2 "a reuse flag"
  if reuseWord > 1 then
    throw (IO.userError "Wasm local slots reuse flag is not Boolean")
  let defCount ← readNat context total 3 "a definition count"
  let (defs, useCountIndex) ← readPairs context total 4 defCount
  let useCount ← readNat context total useCountIndex "a use count"
  let (uses, boundaryCountIndex) ← readPairs context total (useCountIndex + 1) useCount
  let boundaryCount ← readNat context total boundaryCountIndex "a boundary count"
  let (boundaries, loopCountIndex) ← readNats context total (boundaryCountIndex + 1) boundaryCount
  let loopCount ← readNat context total loopCountIndex "a loop count"
  let (loops, finalIndex) ← readPairs context total (loopCountIndex + 1) loopCount
  if finalIndex != total then
    throw (IO.userError "Wasm local slots input has trailing words")
  let result := wlPlan {
    paramCount := paramCount
    bodyCount := bodyCount
    reuse := reuseWord == 1
    defs := defs
    uses := uses
    boundaries := boundaries
    loops := loops
  }
  let assignmentWords := result.assignments.flatMap fun pair =>
    [UInt64.ofNat pair.1, UInt64.ofNat pair.2]
  writeAll context (
    [UInt64.ofNat result.assignments.length] ++ assignmentWords ++
      [UInt64.ofNat result.scratchLocal, UInt64.ofNat result.nextLocal])

end ParserProofs.Runtime.WasmLocalSlotsFFI
