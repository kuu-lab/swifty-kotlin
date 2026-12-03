/-
FFI for the serializer mask plan.

Input words: `[count, flag0, flag1, ...]` — one word per element, nonzero
when the element carries a default value.
Output words: `[allMask, optionalMask, requiredMask]`.
-/
import ParserProofs.SerializerMask

namespace ParserProofs.Runtime.SerializerMaskFFI

open ParserProofs

@[extern "kswiftk_lean_serializer_mask_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_serializer_mask_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_serializer_mask_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount == 0 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let hasDefault := fun i => readWord context (UInt64.ofNat (1 + i)) != 0
  let (all, optional, required) := smPlan count hasDefault
  writeWord context (UInt64.ofNat all)
  writeWord context (UInt64.ofNat optional)
  writeWord context (UInt64.ofNat required)
  return 3

end ParserProofs.Runtime.SerializerMaskFFI
