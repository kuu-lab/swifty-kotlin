/-
Record-shaped wasm element-table slot registration for the generated scan
binding. Input layout `[tableCount, table..., function]`; slot and the new
table count are fixed outputs with the complete new table in the trailing
array. Malformed input reports valid = 0.
-/
import ParserProofs.WasmTableSlots

namespace ParserProofs.Runtime.WasmTableSlots

open ParserProofs.WasmTableSlots

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  slot : UInt64
  tableCount : UInt64
  table : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let total := input.words.size
  if total < 1 then
    ⟨0, 0, 0, #[]⟩
  else
    let tableCount := (input.words.getD 0 0).toNat
    if tableCount + 2 != total then
      ⟨0, 0, 0, #[]⟩
    else
      let table := (List.range tableCount).map fun offset =>
        (input.words.getD (offset + 1) 0).toNat
      let function := (input.words.getD (tableCount + 1) 0).toNat
      let (slot, newTable) := wtRegister table function
      ⟨1, UInt64.ofNat slot, UInt64.ofNat newTable.length, (newTable.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.WasmTableSlots
