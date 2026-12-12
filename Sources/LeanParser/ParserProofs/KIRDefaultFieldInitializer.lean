import Init.Data.Float.Float32

namespace ParserProofs.KIRDefaultFieldInitializer

inductive FieldKind where
  | other | unit | reference | boolean | char | signedInteger | unsignedInteger | float | double
  deriving DecidableEq

inductive Nullability where
  | nonNull | nullable | platform
  deriving DecidableEq

inductive LiteralKind where
  | other | null | boolean | char | signedInteger | unsignedInteger | float | double
  deriving DecidableEq

def isDefaultValue (field : FieldKind) (nullability : Nullability)
    (literal : LiteralKind) (bits : UInt64) : Bool :=
  match literal with
  | .null => field != .other && (nullability == .nullable || (field == .unit && nullability == .platform))
  | _ =>
    if nullability != .nonNull then false else
      match field, literal with
      | .boolean, .boolean | .char, .char | .signedInteger, .signedInteger
      | .unsignedInteger, .signedInteger | .unsignedInteger, .unsignedInteger
      | .double, .double => bits == 0
      | .float, .float | .float, .double => (Float.ofBits bits).toFloat32.toBits == 0
      | .double, .float => (Float.ofBits bits).toFloat32.toFloat.toBits == 0
      | _, _ => false

theorem platformNullOnlyForUnit (field : FieldKind) (bits : UInt64) :
    isDefaultValue field .platform .null bits = (field == .unit) := by
  cases field <;> rfl

theorem nullableFieldsOnlyOmitNull (field : FieldKind) (literal : LiteralKind) (bits : UInt64) :
    isDefaultValue field .nullable literal bits = (field != .other && literal == .null) := by
  cases field <;> cases literal <;> rfl

theorem nonNullNeverOmitsNull (field : FieldKind) (bits : UInt64) :
    isDefaultValue field .nonNull .null bits = false := by
  cases field <;> rfl

theorem doubleLiteralOmittedForDoubleExactlyWhenPositiveZero (bits : UInt64) :
    isDefaultValue .double .nonNull .double bits = (bits == 0) := rfl

end ParserProofs.KIRDefaultFieldInitializer
