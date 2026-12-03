import ParserProofs.PrefixUnaryDispatch

/-!
FFI wrapper for prefix-unary dispatch.
Input: `[2, currentWord, nextWord]`; absent lookahead is encoded as zero.
Output: one dispatch action.
-/
namespace ParserProofs.Runtime.PrefixUnaryDispatchFFI

open ParserProofs

@[extern "kswiftk_lean_prefix_unary_dispatch_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_prefix_unary_dispatch_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_prefix_unary_dispatch_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 3 then
    return failure
  if (readWord context 0).toNat != 2 then
    return failure
  let action := puDispatch (readWord context 1).toNat (readWord context 2).toNat
  writeWord context (UInt64.ofNat action)
  return 1

end ParserProofs.Runtime.PrefixUnaryDispatchFFI
