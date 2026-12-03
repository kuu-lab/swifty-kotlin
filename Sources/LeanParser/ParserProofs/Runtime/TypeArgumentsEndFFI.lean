import ParserProofs.TypeArgumentsEnd

/-!
FFI wrapper for the annotation type-arguments end scan.

Input words: `[count, startPos, tokenClass(0), ..., tokenClass(count-1)]`
where `startPos` is the absolute index of the first scanned token.
Output words: `[endIndex]` (absolute index just past the closing `>`, 0 = incomplete).
-/
namespace ParserProofs.Runtime.TypeArgumentsEndFFI

open ParserProofs

@[extern "kswiftk_lean_type_arguments_end_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_type_arguments_end_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_type_arguments_end_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let count := (readWord context 0).toNat
  let startPos := (readWord context 1).toNat
  if inputCount < UInt64.ofNat (2 + count) then
    return failure
  let mut tokens : List Nat := []
  for i in [0:count] do
    tokens := (readWord context (UInt64.ofNat (2 + i))).toNat :: tokens
  let result := taScan tokens.reverse startPos
  writeWord context (UInt64.ofNat result)
  return 1

end ParserProofs.Runtime.TypeArgumentsEndFFI
