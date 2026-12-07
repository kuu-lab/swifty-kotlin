import ParserProofs.Runtime.LeanBatch
import ParserProofs.WasmStorageSections

namespace ParserProofs.Runtime.WasmStorageSectionsFFI

open ParserProofs.WasmStorageSections

/- Input words: table function count, memory minimum pages, then (mutable, i64 bits) pairs. -/
@[export kswiftk_lean_wasm_storage_sections_compute]
def compute (context inputCount : USize) : IO Unit := do
  let wordCount := inputCount.toNat
  if wordCount < 2 || wordCount % 2 != 0 then
    throw (IO.userError "Invalid Wasm storage sections input length")
  let functionCount := (← LeanBatch.read context 0).toNat
  let minPages := (← LeanBatch.read context 1).toNat
  let mut globals : List Global := []
  for index in [1:wordCount / 2] do
    let flag ← LeanBatch.read context (2 * index).toUSize
    if flag > 1 then
      throw (IO.userError "Invalid Wasm global mutability")
    let bits ← LeanBatch.read context (2 * index + 1).toUSize
    globals := ⟨flag == 1, bits.toInt64.toInt⟩ :: globals
  for byte in encode functionCount minPages globals.reverse do
    LeanBatch.append context (UInt64.ofNat byte)

end ParserProofs.Runtime.WasmStorageSectionsFFI
