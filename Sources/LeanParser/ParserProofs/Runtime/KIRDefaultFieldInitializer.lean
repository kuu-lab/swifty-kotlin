import ParserProofs.KIRDefaultFieldInitializer

namespace ParserProofs.Runtime.KIRDefaultFieldInitializer

open ParserProofs.KIRDefaultFieldInitializer

structure Input where
  field : UInt8
  nullability : UInt8
  literal : UInt8
  bits : UInt64

structure Result where
  shouldOmit : UInt8

private def decodeField : UInt8 → FieldKind
  | 1 => .unit
  | 2 => .reference
  | 3 => .boolean
  | 4 => .char
  | 5 => .signedInteger
  | 6 => .unsignedInteger
  | 7 => .float
  | 8 => .double
  | _ => .other

private def decodeNullability : UInt8 → Option Nullability
  | 0 => some .nonNull
  | 1 => some .nullable
  | 2 => some .platform
  | _ => none

private def decodeLiteral : UInt8 → LiteralKind
  | 1 => .null
  | 2 => .boolean
  | 3 => .char
  | 4 => .signedInteger
  | 5 => .unsignedInteger
  | 6 => .float
  | 7 => .double
  | _ => .other

-- @describe scalar
def run (input : Input) : Result :=
  match decodeNullability input.nullability with
  | some nullability =>
    ⟨if isDefaultValue (decodeField input.field) nullability (decodeLiteral input.literal) input.bits
      then 1 else 0⟩
  | none => ⟨0⟩

end ParserProofs.Runtime.KIRDefaultFieldInitializer
