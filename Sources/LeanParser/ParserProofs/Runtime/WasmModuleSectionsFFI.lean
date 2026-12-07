import ParserProofs.WasmModuleSections

set_option warningAsError true

namespace ParserProofs.Runtime.WasmModuleSectionsFFI

open ParserProofs.WasmModuleSections

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readNat (context : USize) (index : Nat) : Nat :=
  (readInput context (UInt64.ofNat index)).toNat

private def readWords (context : USize) (start stop : Nat) : List Nat := Id.run do
  let mut reversed := []
  for i in [start:stop] do
    reversed := readNat context i :: reversed
  return reversed.reverse

/-- Input words: explicit export count, optional memory name byte count (UINT64_MAX
    for none), table function count, then each export's name length, name bytes,
    kind and index, followed by the memory name bytes and the table indices.
    Output words: export payload byte count, export bytes, then element bytes.
    An absent element section has no payload bytes. -/
@[export kswiftk_lean_wasm_module_sections_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let inputEnd := inputCount.toNat
  let invalidInput := IO.userError "Invalid Wasm module sections word plan"
  if inputEnd < 3 then throw invalidInput
  let exportCount := readNat context 0
  let memoryLength := readInput context 1
  let memoryPresent := memoryLength != 0xFFFFFFFFFFFFFFFF
  let memoryCount := if memoryPresent then memoryLength.toNat else 0
  let tableCount := readNat context 2
  if 3 + exportCount * 3 + memoryCount + tableCount > inputEnd then throw invalidInput
  let tableStart := inputEnd - tableCount
  let memoryStart := tableStart - memoryCount
  let mut cursor := 3
  let mut reversedExports := []
  for _ in [:exportCount] do
    if cursor >= memoryStart then throw invalidInput
    let nameEnd := cursor + 1 + readNat context cursor
    if nameEnd + 2 > memoryStart then throw invalidInput
    let name := readWords context (cursor + 1) nameEnd
    reversedExports := ⟨name, readNat context nameEnd, readNat context (nameEnd + 1)⟩ :: reversedExports
    cursor := nameEnd + 2
  if cursor != memoryStart then throw invalidInput
  let memoryName := if memoryPresent then some (readWords context memoryStart tableStart) else none
  let exportBytes := encodeExports reversedExports.reverse memoryName
  let elementBytes := (encodeElements (readWords context tableStart inputEnd)).getD []
  writeOutput context 0 (UInt64.ofNat exportBytes.length)
  let mut outputIndex := 1
  for byte in exportBytes do
    writeOutput context outputIndex (UInt64.ofNat byte)
    outputIndex := outputIndex + 1
  for byte in elementBytes do
    writeOutput context outputIndex (UInt64.ofNat byte)
    outputIndex := outputIndex + 1
  return outputIndex

end ParserProofs.Runtime.WasmModuleSectionsFFI
