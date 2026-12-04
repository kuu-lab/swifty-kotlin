import ParserProofs.WasmTableSlots

set_option warningAsError true

namespace ParserProofs.Runtime.WasmTableSlotsFFI

open ParserProofs.WasmTableSlots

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
    throw (IO.userError s!"Wasm table slots expects {label}")
  return (readInput context (UInt64.ofNat index)).toNat

/-- Input is the current element-table count and function row, followed by the
    function reference to register. Output is its slot, the new table count,
    and the complete new element table. -/
@[export kswiftk_lean_wasm_table_slots_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  let tableCount ← readNat context total 0 "a table count"
  if tableCount + 2 != total then
    throw (IO.userError "Wasm table slots input length does not match its table count")
  let mut reversedTable : List Nat := []
  for offset in [:tableCount] do
    reversedTable := (readInput context (UInt64.ofNat (offset + 1))).toNat :: reversedTable
  let function ← readNat context total (tableCount + 1) "a function reference"
  let (slot, table) := wtRegister reversedTable.reverse function
  writeAll context (
    [UInt64.ofNat slot, UInt64.ofNat table.length] ++ table.map UInt64.ofNat)

end ParserProofs.Runtime.WasmTableSlotsFFI
