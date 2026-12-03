import ParserProofs.TrailingLambdaAcceptance

/-!
FFI wrapper for trailing-lambda acceptance.

Input words: `[count, word(0), ..., word(count-1)]`.
Output: one word — 1 when the token prefix can accept a trailing lambda, else 0.
-/
namespace ParserProofs.Runtime.TrailingLambdaAcceptanceFFI

open ParserProofs

@[extern "kswiftk_lean_trailing_lambda_acceptance_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_trailing_lambda_acceptance_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_trailing_lambda_acceptance_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let mut words : List Nat := []
  for i in [0:count] do
    words := (readWord context (UInt64.ofNat (1 + i))).toNat :: words
  writeWord context (if tlaAccept words.reverse then 1 else 0)
  return 1

end ParserProofs.Runtime.TrailingLambdaAcceptanceFFI
