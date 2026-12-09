import ParserProofs.ImportedMethodResolution

namespace ParserProofs.Runtime.ImportedMethodResolutionFFI

open ImportedMethodResolution

@[extern "kswiftk_lean_imported_method_read_word"]
private opaque readWord (context : USize) (index : USize) : UInt64

@[extern "kswiftk_lean_imported_method_read_signature"]
private opaque readSignature (context : USize) (source : UInt8) (index : USize) : IO ByteArray

@[extern "kswiftk_lean_imported_method_load_shape"]
private opaque loadShape (context : USize) (index : USize) : IO UInt64

private def decodeShape (tag arity : UInt64) : Option Shape :=
  if tag == 0 then none else some ⟨arity, tag == 2⟩

@[export kswiftk_lean_imported_method_resolve]
def resolve (context count : USize) (arity : UInt64) (isSuspend : UInt8) : IO UInt64 := do
  let mut candidates := []
  for i in [:count.toNat] do
    let word := fun field => readWord context (USize.ofNat (i * 5 + field))
    let compactTag := word 1
    candidates := {
      index := i
      symbolID := word 0
      isIndexed := compactTag != 0
      compactShape := if compactTag < 2 then none else decodeShape (compactTag - 1) (word 2)
      shellShape := decodeShape (word 3) (word 4)
    } :: candidates
  let signatures : Signatures IO := {
    requested := readSignature context 0 0
    indexed := fun i => readSignature context 1 (USize.ofNat i)
    loadShape := fun i => do
      let encoded ← loadShape context (USize.ofNat i)
      return if encoded == (0xffffffffffffffff : UInt64) then none else some ⟨encoded / 2, encoded % 2 == 1⟩
    mangled := fun i => readSignature context 2 (USize.ofNat i)
  }
  return match ← ImportedMethodResolution.resolve ⟨arity, isSuspend != 0⟩ candidates.reverse signatures with
    | none => 0
    | some index => UInt64.ofNat (index + 1)

end ParserProofs.Runtime.ImportedMethodResolutionFFI
