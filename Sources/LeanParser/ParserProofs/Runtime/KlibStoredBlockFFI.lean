import ParserProofs.KlibStoredBlock

/-!
FFI wrapper for DEFLATE stored-block planning.

Input layout is exactly eight words:
`[bitCount, index, inputCount, outputRemaining, lenLo, lenHi, nlenLo, nlenHi]`.
Positions are byte offsets in the compressed input slice. The four LEN/NLEN
bytes are transported separately because the payload bytes themselves are not
inspected; the plan validates only their range and complement.

Output is `[0, alignedPosition, length, copyStart, copyEnd, nextPosition]` on
success. Errors are `[1]` for truncated input, `[2]` for LEN/NLEN mismatch,
and `[3]` for exceeding the remaining declared output size.
-/

namespace ParserProofs.Runtime.KlibStoredBlockFFI

open ParserProofs.KlibStoredBlock

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def byteInWord (context : USize) (index : Nat) : Option Nat :=
  let value := (readInput context index.toUInt64).toNat
  if value <= 255 then some value else none

@[export kswiftk_lean_klib_stored_block_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount != 8 then
    return failure
  let index := (readInput context 1).toNat
  let count := (readInput context 2).toNat
  if index > count then
    return failure
  let some lenLo := byteInWord context 4 | return failure
  let some lenHi := byteInWord context 5 | return failure
  let some nlenLo := byteInWord context 6 | return failure
  let some nlenHi := byteInWord context 7 | return failure
  let input : Input := {
    bitCount := (readInput context 0).toNat
    index := index
    inputCount := count
    outputRemaining := (readInput context 3).toNat
    lenLo := lenLo
    lenHi := lenHi
    nlenLo := nlenLo
    nlenHi := nlenHi
  }
  match plan input with
  | .ok result =>
    let values := [
      0,
      result.alignedPosition,
      result.length,
      result.copyStart,
      result.copyEnd,
      result.nextPosition,
    ]
    let mut written : UInt64 := 0
    for value in values do
      writeOutput context written value.toUInt64
      written := written + 1
    return written
  | .error .truncatedInput =>
    writeOutput context 0 1
    return 1
  | .error .lenMismatch =>
    writeOutput context 0 2
    return 1
  | .error .outputLimit =>
    writeOutput context 0 3
    return 1

end ParserProofs.Runtime.KlibStoredBlockFFI
