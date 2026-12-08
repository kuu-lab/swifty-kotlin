/-
Record-shaped string field index decision for the generated scalar binding.
-/
import ParserProofs.PhysicalTypeLowering

namespace ParserProofs.Runtime.PhysicalFieldIndex

structure FieldIndexInput where
  field : UInt8

structure FieldIndexResult where
  index : UInt8

private def decodeField (tag : UInt8) : ParserProofs.StringField :=
  match tag.toNat with
  | 0 => .data
  | 1 => .length
  | 2 => .byteCount
  | _ => .hash

-- @describe scalar
def run (input : FieldIndexInput) : FieldIndexResult :=
  ⟨UInt8.ofNat (ParserProofs.fieldIndex (decodeField input.field))⟩

end ParserProofs.Runtime.PhysicalFieldIndex
