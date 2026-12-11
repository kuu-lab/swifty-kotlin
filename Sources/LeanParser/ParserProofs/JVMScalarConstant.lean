/-
JVM scalar constant selection for Kotlin primitive companion constants.

This module models the constant selection that the Swift JVM frontend
performs for member reads such as `Int.MAX_VALUE`, `Char.MIN_SURROGATE`,
`Double.POSITIVE_INFINITY`, `Int.SIZE_BITS` and the `java.lang.Math` `PI`/`E`
pair. The selection is a pure function of three facts gathered by the
compiler:

- the fully qualified name components of the receiver declaration, before
  any trailing `Companion` component is stripped,
- the member name bytes,
- whether the declaration site is outside user sources (the standard
  library or the platform), which the `java.lang.Math` path requires.

The consumer contracts in the bundled standard library declare these
properties as `null!!` stubs, so the compiler must inline the constants;
there is no runtime fallback. All matching is byte exact and case
sensitive. Names travel as UTF-8 byte lists so that backticked identifiers
cannot confuse the matcher. Bit patterns are transported as `UInt64`
values whose low bits carry the constant in its emission width:

- `int32` plans use the low 32 bits, already truncated or sign extended
  exactly as the legacy emission (`UByte`/`UShort` maxima sign extend to
  `0xFFFFFFFF`),
- `long64` and `double64` plans use all 64 bits,
- `float32` plans use the low 32 bits.
-/
namespace ParserProofs.JVMScalarConstant

/-- UTF-8 bytes of an ASCII literal, for byte-exact comparisons. -/
def lit (s : String) : List UInt8 := s.toUTF8.toList

inductive Primitive where
  | char | byte | short | uint | ulong | ubyte | ushort | int | long | float | double
  deriving DecidableEq, Repr

inductive MemberKind where
  | sizeBits | sizeBytes
  | nan | positiveInfinity | negativeInfinity
  | minValue | maxValue
  | minHighSurrogate | maxHighSurrogate | minLowSurrogate | maxLowSurrogate
  | minSurrogate | maxSurrogate
  | pi | e
  | unknown
  deriving DecidableEq, Repr

inductive Form where
  | int32 | long64 | float32 | double64
  deriving DecidableEq, Repr

structure ConstantPlan where
  form : Form
  type : Primitive
  bits : UInt64
  deriving DecidableEq, Repr

/-- Storage bit width of the primitive as the legacy selection computed it:
8-bit bytes, 16-bit shorts and chars, 64 bits for the JVM stack-width-2
types, and 32 bits otherwise. -/
def Primitive.widthBits : Primitive → Nat
  | .byte | .ubyte => 8
  | .char | .short | .ushort => 16
  | .long | .ulong | .double => 64
  | _ => 32

def Primitive.isFloating : Primitive → Bool
  | .float | .double => true
  | _ => false

/-- JVM stack width 2 (`long`/`ulong`/`double`). -/
def Primitive.isWide : Primitive → Bool
  | .long | .ulong | .double => true
  | _ => false

/-- Unsigned integral carriers; `char` follows the unsigned boundary rule. -/
def Primitive.isUnsignedIntegral : Primitive → Bool
  | .uint | .ulong | .ubyte | .ushort | .char => true
  | _ => false

/-- Byte-exact member name recognition. Every name that the selection can
fold is listed here; anything else is `unknown` and never folds. -/
def recognizeMember (name : List UInt8) : MemberKind :=
  if name == lit "SIZE_BITS" then .sizeBits
  else if name == lit "SIZE_BYTES" then .sizeBytes
  else if name == lit "NaN" then .nan
  else if name == lit "POSITIVE_INFINITY" then .positiveInfinity
  else if name == lit "NEGATIVE_INFINITY" then .negativeInfinity
  else if name == lit "MIN_VALUE" then .minValue
  else if name == lit "MAX_VALUE" then .maxValue
  else if name == lit "MIN_HIGH_SURROGATE" then .minHighSurrogate
  else if name == lit "MAX_HIGH_SURROGATE" then .maxHighSurrogate
  else if name == lit "MIN_LOW_SURROGATE" then .minLowSurrogate
  else if name == lit "MAX_LOW_SURROGATE" then .maxLowSurrogate
  else if name == lit "MIN_SURROGATE" then .minSurrogate
  else if name == lit "MAX_SURROGATE" then .maxSurrogate
  else if name == lit "PI" then .pi
  else if name == lit "E" then .e
  else .unknown

/-- The Kotlin simple name of each primitive companion owner. -/
def primitiveForName (name : List UInt8) : Option Primitive :=
  if name == lit "Char" then some .char
  else if name == lit "Byte" then some .byte
  else if name == lit "Short" then some .short
  else if name == lit "UInt" then some .uint
  else if name == lit "ULong" then some .ulong
  else if name == lit "UByte" then some .ubyte
  else if name == lit "UShort" then some .ushort
  else if name == lit "Int" then some .int
  else if name == lit "Long" then some .long
  else if name == lit "Float" then some .float
  else if name == lit "Double" then some .double
  else none

/-- IEEE 754 bit patterns of the `java.lang.Math` constants. -/
def mathPiBits : UInt64 := 0x400921FB54442D18
def mathEBits : UInt64 := 0x4005BF0A8B145769

/-- IEEE 754 bit patterns of the floating-point companion constants in the
emission width of `prim`: the low 32 bits for `float`, all 64 for `double`.
`minValue` is the least nonzero magnitude and `maxValue` the greatest
finite magnitude, matching the Kotlin contract. -/
def floatConstantBits (prim : Primitive) : MemberKind → Option UInt64
  | .nan => some (if prim == .float then 0x7FC00000 else 0x7FF8000000000000)
  | .positiveInfinity => some (if prim == .float then 0x7F800000 else 0x7FF0000000000000)
  | .negativeInfinity => some (if prim == .float then 0xFF800000 else 0xFFF0000000000000)
  | .minValue => some 0x1
  | .maxValue => some (if prim == .float then 0x7F7FFFFF else 0x7FEFFFFFFFFFFFFF)
  | _ => none

/-- Char surrogate constants. The consumer contracts declare these as
`null!!` stubs, so they must be inlined. -/
def surrogateConstantBits : MemberKind → Option UInt64
  | .minHighSurrogate => some 0xD800
  | .maxHighSurrogate => some 0xDBFF
  | .minLowSurrogate => some 0xDC00
  | .maxLowSurrogate => some 0xDFFF
  | .minSurrogate => some 0xD800
  | .maxSurrogate => some 0xDFFF
  | _ => none

/-- Raw integral boundary in two's complement, before emission truncation.
Unsigned types span `0` to `2^bits - 1` (all ones for 64 bits); signed
types span `-2^(bits-1)` to `2^(bits-1) - 1` (`Int64` extremes for 64
bits). -/
def integralMagnitude (prim : Primitive) (minimum : Bool) : UInt64 :=
  let bits := prim.widthBits
  if prim.isUnsignedIntegral then
    if minimum then 0
    else if bits == 64 then 0xFFFFFFFFFFFFFFFF
    else ((1 : UInt64) <<< bits.toUInt64) - 1
  else if bits == 64 then
    if minimum then 0x8000000000000000 else 0x7FFFFFFFFFFFFFFF
  else if minimum then
    0 - ((1 : UInt64) <<< (bits.toUInt64 - 1))
  else
    ((1 : UInt64) <<< (bits.toUInt64 - 1)) - 1

/-- Emission truncation to the 32-bit integer payload. `UByte` and
`UShort` sign extend through their signed carriers exactly like the legacy
`Int32(Int8/Int16(truncatingIfNeeded:))` chain; every other type keeps the
low 32 bits. -/
def truncate32 (prim : Primitive) (raw : UInt64) : UInt64 :=
  if prim == .ubyte then
    let low := raw &&& 0xFF
    if low &&& 0x80 != 0 then low ||| 0xFFFFFF00 else low
  else if prim == .ushort then
    let low := raw &&& 0xFFFF
    if low &&& 0x8000 != 0 then low ||| 0xFFFF0000 else low
  else
    raw &&& 0xFFFFFFFF

/-- Integral boundary plans. Wide types emit `long64` with the full
two's complement pattern; every other type emits the truncated `int32`
payload. -/
def integralBoundary (prim : Primitive) (kind : MemberKind) : Option ConstantPlan :=
  let minimum := kind == .minValue
  if minimum || kind == .maxValue then
    let raw := integralMagnitude prim minimum
    if prim.isWide then
      some ⟨.long64, prim, raw⟩
    else
      some ⟨.int32, prim, truncate32 prim raw⟩
  else
    none

/-- Constant selection within one resolved primitive companion, in the
legacy order: size members first (they exist on every primitive, including
the floating-point types), then floating-point constants, then the Char
surrogate table, then the integral boundaries. Floating-point types never
reach the integral path because their member switch is exhaustive. -/
def selectPrimitiveConstant (prim : Primitive) (kind : MemberKind) : Option ConstantPlan :=
  let bits := prim.widthBits
  if kind == .sizeBits then
    some ⟨.int32, .int, bits.toUInt64⟩
  else if kind == .sizeBytes then
    some ⟨.int32, .int, (bits / 8).toUInt64⟩
  else if prim.isFloating then
    match floatConstantBits prim kind with
    | some value => some ⟨if prim == .float then .float32 else .double64, prim, value⟩
    | none => none
  else if prim == .char then
    match surrogateConstantBits kind with
    | some value => some ⟨.int32, .char, value⟩
    | none => integralBoundary prim kind
  else
    integralBoundary prim kind

/-- Drop exactly one trailing `Companion` component, as the legacy
selection did before matching. -/
def stripCompanion (components : List (List UInt8)) : List (List UInt8) :=
  if components.getLast? == some (lit "Companion") then components.dropLast else components

/-- The full constant selection. The `java.lang.Math` path requires a
non-user declaration site and answers `PI`/`E` only; the primitive path
requires exactly two components headed by `kotlin`. Everything else is
not a scalar constant. -/
def selectConstant (components : List (List UInt8)) (member : List UInt8) (nonUserOrigin : Bool) :
    Option ConstantPlan :=
  let stripped := stripCompanion components
  let kind := recognizeMember member
  if stripped == [lit "java", lit "lang", lit "Math"] && nonUserOrigin then
    match kind with
    | .pi => some ⟨.double64, .double, mathPiBits⟩
    | .e => some ⟨.double64, .double, mathEBits⟩
    | _ => none
  else
    match stripped with
    | [kotlin, name] =>
      if kotlin == lit "kotlin" then
        match primitiveForName name with
        | some prim => selectPrimitiveConstant prim kind
        | none => none
      else none
    | _ => none

def isSurrogateKind : MemberKind → Bool
  | .minHighSurrogate | .maxHighSurrogate | .minLowSurrogate | .maxLowSurrogate
  | .minSurrogate | .maxSurrogate => true
  | _ => false

/-- The emission form of a selection, when one exists. -/
def selectForm (prim : Primitive) (kind : MemberKind) : Option Form :=
  (selectPrimitiveConstant prim kind).map ConstantPlan.form

section proofs

/-- Members outside the recognized set never fold, for any primitive. -/
theorem unknown_member_primitive_none (prim : Primitive) :
    selectPrimitiveConstant prim .unknown = none := by
  cases prim <;> native_decide

/-- Members outside the recognized set never fold, for any receiver shape
and origin. The proof reduces the receiver shape analysis to the finite
primitive matrix. -/
theorem unknown_member_none (components : List (List UInt8)) (member : List UInt8) (origin : Bool)
    (h : recognizeMember member = .unknown) :
    selectConstant components member origin = none := by
  simp only [selectConstant, h]
  repeat' split
  all_goals first | rfl | exact unknown_member_primitive_none _

/-- The `long64` emission form is reserved for the two stack-width-2
integral types. -/
theorem long_form_wide (prim : Primitive) (kind : MemberKind) :
    selectForm prim kind = some .long64 → prim = .long ∨ prim = .ulong := by
  cases prim <;> cases kind <;> native_decide

/-- The floating emission forms only carry floating-point types, and each
floating type keeps its own emission width. -/
theorem float_form_floating (prim : Primitive) (kind : MemberKind) :
    (selectForm prim kind = some .float32 → prim = .float) ∧
    (selectForm prim kind = some .double64 → prim = .double) := by
  cases prim <;> cases kind <;> native_decide

/-- The plan type is always the matched primitive itself, or `int` for the
size members. -/
theorem type_is_prim_or_int (prim : Primitive) (kind : MemberKind) :
    (match selectPrimitiveConstant prim kind with
     | some plan => plan.type == prim || plan.type == .int
     | none => true) = true := by
  cases prim <;> cases kind <;> native_decide

/-- Surrogate members only fold on `char`. -/
theorem surrogate_char_only (prim : Primitive) (kind : MemberKind) :
    isSurrogateKind kind = true → (selectPrimitiveConstant prim kind).isSome = true →
      prim = .char := by
  cases prim <;> cases kind <;> native_decide

/-- Every folding primitive member is either a size member, a
floating-point constant on a floating type, a surrogate on `char`, or an
integral boundary; in particular `int32` plans on `char` carry either the
surrogate table or the `0`/`0xFFFF` boundaries. -/
theorem char_int32_values (kind : MemberKind) :
    (match selectPrimitiveConstant .char kind with
     | some plan =>
       plan.bits == 0 || plan.bits == 0xFFFF ||
         (0xD800 ≤ plan.bits && plan.bits ≤ 0xDFFF) ||
         plan.type == .int
     | none => true) = true := by
  cases kind <;> native_decide

end proofs

end ParserProofs.JVMScalarConstant
