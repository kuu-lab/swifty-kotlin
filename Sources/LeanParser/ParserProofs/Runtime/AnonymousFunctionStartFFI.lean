import ParserProofs.AnonymousFunctionStart

/-!
FFI wrapper for anonymous-function literal start lookahead.
Input: `[count, word(0), ..., word(count-1)]`. Output: 1 when accepted, 0 otherwise.
-/
namespace ParserProofs.Runtime.AnonymousFunctionStartFFI

open ParserProofs

@[extern "kswiftk_lean_anonymous_function_start_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_anonymous_function_start_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_anonymous_function_start_compute]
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
  writeWord context (if afStartsAnonymousFunction words.reverse then 1 else 0)
  return 1

end ParserProofs.Runtime.AnonymousFunctionStartFFI
