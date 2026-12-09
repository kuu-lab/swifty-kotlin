import ParserProofs.NativeVTableRootABI

set_option warningAsError true

namespace ParserProofs.Runtime.NativeVTableRootABIFFI

open ParserProofs.NativeVTableRootABI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readNat (context : USize) (total index : Nat) : IO Nat := do
  if index >= total then
    throw (IO.userError "native vtable root ABI input ended before its declared length")
  return (readInput context (UInt64.ofNat index)).toNat

@[export kswiftk_lean_native_vtable_root_abi_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  if total < 2 then
    throw (IO.userError "native vtable root ABI input is missing its header")
  let slot ← readNat context total 0
  let candidateCount ← readNat context total 1
  if candidateCount * 4 + 2 != total then
    throw (IO.userError "native vtable root ABI input length does not match its candidate count")
  let mut reversedCandidates : List Candidate := []
  for index in [:candidateCount] do
    let base := 2 + index * 4
    let candidateSlot ← readNat context total base
    let distanceCode ← readNat context total (base + 1)
    let symbolID ← readNat context total (base + 2)
    let hasABI ← readNat context total (base + 3)
    if hasABI > 1 then
      throw (IO.userError "native vtable root ABI candidate has an invalid ABI flag")
    let nominalDistance := if distanceCode == 0 then none else some (distanceCode - 1)
    reversedCandidates :=
      ⟨candidateSlot, nominalDistance, symbolID, hasABI == 1⟩ :: reversedCandidates
  let selected := selectRootCandidateIndex slot reversedCandidates.reverse
  let encoded := selected.map (fun index => UInt64.ofNat (index + 1)) |>.getD 0
  writeOutput context 0 encoded
  return 1

end ParserProofs.Runtime.NativeVTableRootABIFFI
