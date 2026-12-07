import ParserProofs.JVMMetadataIndexedTypes

namespace JVMMetadataIndexedTypes

@[extern "kswiftk_lean_jvm_metadata_type_load"]
opaque loadNode (context : USize) (reference : UInt64) : IO UInt64

@[extern "kswiftk_lean_jvm_metadata_type_child"]
opaque readChild (context index : USize) : IO UInt64

@[extern "kswiftk_lean_jvm_metadata_type_finish"]
opaque finishNode (context : USize) (reference : UInt64) (nullable : Bool) : IO Bool

def decodeReference (raw : UInt64) : Reference :=
  if raw.toNat < 2 ^ 63 then .indexed raw.toNat
  else .inline raw.toNat

def encodeReference : Reference → UInt64
  | .indexed id | .inline id => UInt64.ofNat id

theorem referenceRoundTrip (raw : UInt64) : encodeReference (decodeReference raw) = raw := by
  unfold decodeReference
  split <;> simp [encodeReference]

def loadShape (context : USize) (reference : Reference) : OptionT IO (Shape UInt64) := do
  let raw := encodeReference reference
  let header ← loadNode context raw
  if header == UInt64.ofNat (UInt64.size - 1) then
    failure
  else
    let children ← (List.range (header.toNat / 2)).mapM fun index =>
      decodeReference <$> readChild context index.toUSize
    pure ⟨raw, header.toNat % 2 == 1, children⟩

@[export kswiftk_lean_jvm_metadata_type_expand]
def expandFromSwift (context : USize) (root : UInt64) (tableSize firstNullable : USize) : IO Bool := do
  let result ← (expand (loadShape context)
    (fun raw nullable (_ : List Unit) => do
      if ← finishNode context raw nullable then pure () else failure)
    tableSize.toNat firstNullable.toNat maxDepth [] (decodeReference root)).run
  pure result.isSome

end JVMMetadataIndexedTypes
