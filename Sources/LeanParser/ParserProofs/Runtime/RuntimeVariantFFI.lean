import ParserProofs.RuntimeVariant

/-!
FFI wrapper for Gradle runtime variant selection.

Input layout: `[variantCount, variant...]`; each variant is five small attribute
class words `[category, usage, platform, environment, elements]`, encoded by
Swift as documented in `RuntimeVariant.lean`. Output is `[0, 0]` when no
candidate is eligible, or `[1, position]` for the selected declaration-order
position.
-/
namespace ParserProofs.Runtime.RuntimeVariantFFI

open ParserProofs.RuntimeVariant

@[extern "kswiftk_lean_runtime_variant_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_runtime_variant_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def readVariants (context : USize) (inputCount count : Nat) : Option (Array RVVariant) := do
  guard (count ≤ inputCount / 5)
  let mut variants := Array.mkEmpty count
  for index in [:count] do
    let base := 1 + index * 5
    variants := variants.push ({
      category := (readWord context base.toUInt64).toNat
      usage := (readWord context (base + 1).toUInt64).toNat
      platform := (readWord context (base + 2).toUInt64).toNat
      environment := (readWord context (base + 3).toUInt64).toNat
      elements := (readWord context (base + 4).toUInt64).toNat
    } : RVVariant)
  return variants

@[export kswiftk_lean_runtime_variant_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 1 then
    return failure
  let variantCount := (readWord context 0).toNat
  if count != 1 + variantCount * 5 then
    return failure
  let some variants := readVariants context (count - 1) variantCount | return failure
  match rvSelect variants with
  | none =>
    writeWord context 0
    writeWord context 0
  | some position =>
    writeWord context 1
    writeWord context position.toUInt64
  return 2

end ParserProofs.Runtime.RuntimeVariantFFI
