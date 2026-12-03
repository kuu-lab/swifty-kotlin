import ParserProofs.FunctionTypeCallableReceiver

set_option warningAsError true

/-!
FFI wrapper for the function-type callable-reference receiver scan.

Input words: `[count, word(0), ..., word(count-1)]`.
Output words: `[matched, closeIndex]`, where `closeIndex` is the offset of
the outer closing parenthesis relative to word(0), or the scan end when no
closing parenthesis is found.
-/
namespace ParserProofs.Runtime.FunctionTypeCallableReceiverFFI

open ParserProofs

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (context : USize) (index : UInt64) (word : UInt64) : IO Unit

@[export kswiftk_lean_function_type_callable_receiver_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount != UInt64.ofNat (1 + count) then
    return failure
  let mut words : List Nat := []
  for i in [0:count] do
    words := (readWord context (UInt64.ofNat (1 + i))).toNat :: words
  let (matched, closeIndex) := ftcrScanWords words.reverse
  writeWord context 0 (if matched then 1 else 0)
  writeWord context 1 (UInt64.ofNat closeIndex)
  return 2

end ParserProofs.Runtime.FunctionTypeCallableReceiverFFI
