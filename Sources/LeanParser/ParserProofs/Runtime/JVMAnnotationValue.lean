import ParserProofs.JVMAnnotationValue

namespace ParserProofs.Runtime.JVMAnnotationValue

open ParserProofs.JVMAnnotationValue

@[extern "kswiftk_lean_jvm_annotation_byte_at"]
opaque byteAt (context index : USize) : UInt8

def makeInput (context count : USize) : ByteInput :=
  ⟨count.toNat, fun index => byteAt context index.toUSize⟩

-- Preorder records: 8-bit kind followed by three big-endian u2 values decoded
-- into 16-bit fields at bit offsets 8, 24 and 40. The last is the pair name index.
def encode (entry : Entry) : UInt64 :=
  entry.kind.code.toUInt64 ||| (entry.first.toUInt64 <<< 8) |||
    (entry.second.toUInt64 <<< 24) ||| (entry.name.toUInt64 <<< 40)

@[export kswiftk_lean_jvm_annotation_value_compute]
def compute (context count : USize) (skip : Bool) : Option (Nat × Array UInt64) := do
  let result ← scan (makeInput context count) skip
  return (result.endOffset, result.entries.map encode)

@[export kswiftk_lean_jvm_annotation_constant_compute]
def constantBits (context count : USize) (wide : Bool) : UInt64 :=
  let width := if wide then 8 else 4
  (bigEndian (makeInput context count) 0 width).toUInt64

end ParserProofs.Runtime.JVMAnnotationValue
