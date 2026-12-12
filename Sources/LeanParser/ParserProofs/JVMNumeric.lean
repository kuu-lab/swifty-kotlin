set_option warningAsError true

namespace ParserProofs.JVMAggregateNumeric

/-- Numeric primitive elements visible to JVM collection aggregate planning.
    The runtime bridge assigns stable tags to these constructors. -/
inductive Element where
  | byte | short | int | long | float | double
  | ubyte | ushort | uint | ulong
  | char | boolean
  deriving DecidableEq, Repr

/-- JVM accumulator/result types used by numeric aggregate plans. -/
inductive NumericType where
  | int | long | float | double | uint | ulong
  deriving DecidableEq, Repr

def NumericType.width : NumericType → Nat
  | .long | .double | .ulong => 2
  | .int | .float | .uint => 1

structure NumericPlan where
  resultType : NumericType
  accumulatorType : NumericType
  usesCounter : Bool
  emptyAverageIsNaN : Bool
  deriving DecidableEq, Repr

/-- Kotlin's Iterable sum widens Byte and Short to Int, keeps the wide or
    floating signed types, and accumulates small unsigned types in UInt. -/
def sumAccumulatorType : Element → Option NumericType
  | .byte | .short | .int => some .int
  | .long => some .long
  | .float => some .float
  | .double => some .double
  | .ubyte | .ushort | .uint => some .uint
  | .ulong => some .ulong
  | .char | .boolean => none

def averageSupported : Element → Bool
  | .byte | .short | .int | .long | .float | .double => true
  | .ubyte | .ushort | .uint | .ulong | .char | .boolean => false

/-- Numeric shape shared by sum and average. Average always accumulates in
    Double and uses an element counter so an empty input produces NaN. -/
def numericPlan (isAverage : Bool) (element : Element) : Option NumericPlan :=
  if isAverage then
    if averageSupported element then
      some {
        resultType := .double
        accumulatorType := .double
        usesCounter := true
        emptyAverageIsNaN := true
      }
    else none
  else
    match sumAccumulatorType element with
    | none => none
    | some type =>
      some {
        resultType := type
        accumulatorType := type
        usesCounter := false
        emptyAverageIsNaN := false
      }

theorem byte_sum_widens_to_int :
    numericPlan false .byte =
      some ⟨.int, .int, false, false⟩ := rfl

theorem short_sum_widens_to_int :
    numericPlan false .short =
      some ⟨.int, .int, false, false⟩ := rfl

theorem uint_sum_stays_uint :
    numericPlan false .uint =
      some ⟨.uint, .uint, false, false⟩ := rfl

theorem ulong_sum_stays_ulong :
    numericPlan false .ulong =
      some ⟨.ulong, .ulong, false, false⟩ := rfl

theorem char_and_boolean_are_not_sum_elements :
    numericPlan false .char = none ∧ numericPlan false .boolean = none := by
  native_decide

theorem unsigned_types_are_not_average_elements :
    numericPlan true .ubyte = none ∧ numericPlan true .ushort = none ∧
    numericPlan true .uint = none ∧ numericPlan true .ulong = none := by
  native_decide

theorem average_plan_shape (element : Element) (plan : NumericPlan) :
    numericPlan true element = some plan →
    plan.resultType = .double ∧ plan.accumulatorType = .double ∧
      plan.usesCounter = true ∧ plan.emptyAverageIsNaN = true := by
  rcases plan with ⟨resultType, accumulatorType, usesCounter, emptyAverageIsNaN⟩
  cases element <;> cases resultType <;> cases accumulatorType <;>
    cases usesCounter <;> cases emptyAverageIsNaN <;> decide

theorem sum_result_is_accumulator (element : Element) (plan : NumericPlan) :
    numericPlan false element = some plan →
    plan.resultType = plan.accumulatorType := by
  rcases plan with ⟨resultType, accumulatorType, usesCounter, emptyAverageIsNaN⟩
  cases element <;> cases resultType <;> cases accumulatorType <;>
    cases usesCounter <;> cases emptyAverageIsNaN <;> decide

theorem average_double_is_category_two (element : Element) (plan : NumericPlan) :
    numericPlan true element = some plan →
    plan.accumulatorType.width = 2 := by
  intro selected
  have shape := average_plan_shape element plan selected
  exact shape.2.1 ▸ by decide

end ParserProofs.JVMAggregateNumeric

namespace ParserProofs.JVMNullableFloatingEquality

/-- Floating-point primitive families distinguished by the JVM backend. -/
inductive FloatingKind where
  | float | double
  deriving DecidableEq

/-- Static JVM operand shapes relevant to nullable floating equality.
    `otherReference` includes references widened to `Any`/`Object`; those must
    keep wrapper equality rather than entering the IEEE null-aware path. -/
inductive OperandShape where
  | primitiveFloat | primitiveDouble
  | floatWrapper | doubleWrapper
  | otherPrimitive | otherReference
  deriving DecidableEq

/-- Structural equality operators. Every other binary operator is outside
    this route, including identity equality. -/
inductive EqualityOperator where
  | equal | notEqual | nonEquality
  deriving DecidableEq

inductive EqualityRoute where
  | fallback | nullableIEEE
  deriving DecidableEq

structure EqualityDecision where
  route : EqualityRoute
  kind : Option FloatingKind
  inverted : Bool
  deriving DecidableEq

def OperandShape.floatingKind : OperandShape → Option FloatingKind
  | .primitiveFloat | .floatWrapper => some .float
  | .primitiveDouble | .doubleWrapper => some .double
  | .otherPrimitive | .otherReference => none

def OperandShape.isReference : OperandShape → Bool
  | .floatWrapper | .doubleWrapper | .otherReference => true
  | .primitiveFloat | .primitiveDouble | .otherPrimitive => false

def matchingFloatingKind (left right : OperandShape) : Option FloatingKind :=
  match left.floatingKind, right.floatingKind with
  | some leftKind, some rightKind =>
    if leftKind == rightKind then some leftKind else none
  | _, _ => none

/-- The nullable IEEE route requires the same Float or Double family on both
    sides and at least one reference-shaped operand. Two non-null primitives
    stay on the ordinary primitive comparison path. -/
def nullableFloatingKind (left right : OperandShape) : Option FloatingKind :=
  if left.isReference || right.isReference then
    matchingFloatingKind left right
  else
    none

def fallbackDecision : EqualityDecision :=
  { route := .fallback, kind := none, inverted := false }

/-- Select the equality lowering. `!=` uses the same null-aware IEEE comparison
    as `==` and is inverted only after that comparison. -/
def decide (op : EqualityOperator) (left right : OperandShape) : EqualityDecision :=
  match op with
  | .nonEquality => fallbackDecision
  | .equal | .notEqual =>
    match nullableFloatingKind left right with
    | some kind => { route := .nullableIEEE, kind := some kind, inverted := op == .notEqual }
    | none => fallbackDecision

theorem non_equality_never_selects_nullable_ieee (left right : OperandShape) :
    (decide .nonEquality left right).route = .fallback := rfl

/-- Operand order does not affect route selection. This pins the symmetric
    both-null and one-null cases before Swift emits the runtime null tests. -/
theorem selection_is_symmetric (op : EqualityOperator) (left right : OperandShape) :
    let forward := decide op left right
    let backward := decide op right left
    forward.route = backward.route ∧ forward.kind = backward.kind ∧ forward.inverted = backward.inverted := by
  cases op <;> cases left <;> cases right <;> native_decide

theorem nullable_ieee_iff_matching_reference_equality (op : EqualityOperator) (left right : OperandShape) :
    (decide op left right).route = .nullableIEEE ↔
      (op = .equal ∨ op = .notEqual) ∧
      (left.isReference = true ∨ right.isReference = true) ∧
      ∃ kind : FloatingKind, left.floatingKind = some kind ∧ right.floatingKind = some kind := by
  cases op <;> cases left <;> cases right <;>
    simp [decide, fallbackDecision, nullableFloatingKind, matchingFloatingKind,
      OperandShape.isReference, OperandShape.floatingKind]

theorem equality_polarity_is_not_inverted :
    decide .equal .floatWrapper .primitiveFloat =
      { route := .nullableIEEE, kind := some .float, inverted := false } ∧
    decide .equal .doubleWrapper .primitiveDouble =
      { route := .nullableIEEE, kind := some .double, inverted := false } := by
  native_decide

theorem inequality_polarity_is_inverted :
    decide .notEqual .floatWrapper .primitiveFloat =
      { route := .nullableIEEE, kind := some .float, inverted := true } ∧
    decide .notEqual .doubleWrapper .primitiveDouble =
      { route := .nullableIEEE, kind := some .double, inverted := true } := by
  native_decide

theorem wrapper_pairs_select_their_own_family :
    decide .equal .floatWrapper .floatWrapper =
      { route := .nullableIEEE, kind := some .float, inverted := false } ∧
    decide .equal .doubleWrapper .doubleWrapper =
      { route := .nullableIEEE, kind := some .double, inverted := false } := by
  native_decide

/-- Two non-null primitives are deliberately excluded: the normal primitive
    comparison path already supplies IEEE equality without null checks. -/
theorem primitive_only_pairs_fall_back :
    (decide .equal .primitiveFloat .primitiveFloat).route = .fallback ∧
    (decide .notEqual .primitiveDouble .primitiveDouble).route = .fallback ∧
    (decide .equal .primitiveFloat .primitiveDouble).route = .fallback := by
  native_decide

/-- Mixed Float/Double shapes never enter either nullable IEEE path. -/
theorem mixed_families_fall_back :
    (decide .equal .floatWrapper .primitiveDouble).route = .fallback ∧
    (decide .equal .doubleWrapper .primitiveFloat).route = .fallback ∧
    (decide .notEqual .floatWrapper .doubleWrapper).route = .fallback := by
  native_decide

/-- Widening either side to another reference type (including `Any`) keeps
    wrapper/Object equality instead of nullable IEEE comparison. -/
theorem widened_reference_falls_back :
    (decide .equal .otherReference .floatWrapper).route = .fallback ∧
    (decide .equal .floatWrapper .otherReference).route = .fallback ∧
    (decide .notEqual .otherReference .doubleWrapper).route = .fallback ∧
    (decide .notEqual .doubleWrapper .otherReference).route = .fallback := by
  native_decide

theorem non_floating_shapes_fall_back :
    (decide .equal .otherPrimitive .floatWrapper).route = .fallback ∧
    (decide .equal .otherReference .otherReference).route = .fallback ∧
    (decide .notEqual .otherPrimitive .otherPrimitive).route = .fallback := by
  native_decide

end ParserProofs.JVMNullableFloatingEquality

namespace ParserProofs.JVMNumericConversion

inductive Kind where
  | int | long | float | double | boolean | byte | short | char | uint | ulong | ubyte | ushort | unit
  deriving DecidableEq

inductive StackKind where
  | int | long | float | double | empty
  deriving DecidableEq

def Kind.stack : Kind → StackKind
  | .long | .ulong => .long
  | .float => .float
  | .double => .double
  | .unit => .empty
  | _ => .int

def StackKind.width : StackKind → Int
  | .long | .double => 2
  | .empty => 0
  | .int | .float => 1

inductive Opcode where
  | i2l | i2f | i2d | l2i | l2f | l2d | f2i | f2l | f2d | d2i | d2l | d2f | i2b | i2c | i2s
  deriving DecidableEq

def Opcode.byte : Opcode → UInt8
  | .i2l => 0x85 | .i2f => 0x86 | .i2d => 0x87
  | .l2i => 0x88 | .l2f => 0x89 | .l2d => 0x8A
  | .f2i => 0x8B | .f2l => 0x8C | .f2d => 0x8D
  | .d2i => 0x8E | .d2l => 0x8F | .d2f => 0x90
  | .i2b => 0x91 | .i2c => 0x92 | .i2s => 0x93

inductive Step where
  | opcode (op : Opcode)
  | mask8 | mask16 | mask32
  | uintToDouble | ulongToDouble | doubleToUInt | doubleToULong
  deriving DecidableEq

structure Plan where
  steps : List Step
  supported : Bool
  deriving DecidableEq

def narrowing : Kind → Option Opcode
  | .byte | .ubyte => some .i2b
  | .short | .ushort => some .i2s
  | .char => some .i2c
  | _ => none

def zeroExtension : Kind → List Step
  | .ubyte => [.mask8]
  | .ushort => [.mask16]
  | _ => []

def carrierOpcode : StackKind → StackKind → Option Opcode
  | .int, .long => some .i2l
  | .int, .float => some .i2f
  | .int, .double => some .i2d
  | .long, .int => some .l2i
  | .long, .float => some .l2f
  | .long, .double => some .l2d
  | .float, .int => some .f2i
  | .float, .long => some .f2l
  | .float, .double => some .f2d
  | .double, .int => some .d2i
  | .double, .long => some .d2l
  | .double, .float => some .d2f
  | _, _ => none

def isFloating (kind : Kind) : Bool := kind == .float || kind == .double

def carrierSteps (source target : Kind) : Option (List Step) :=
  if source == .boolean || target == .boolean || source == .unit || target == .unit then none
  else if (source == .uint || source == .ulong) && isFloating target then
    some ([if source == .uint then .uintToDouble else .ulongToDouble] ++
      if target == .float then [.opcode .d2f] else [])
  else if isFloating source && (target == .uint || target == .ulong) then
    some ((if source == .float then [.opcode .f2d] else []) ++
      [if target == .uint then .doubleToUInt else .doubleToULong])
  else if source.stack == target.stack then some []
  else (carrierOpcode source.stack target.stack).map fun op =>
    [.opcode op] ++ if source == .uint && target.stack == .long then [.mask32] else []

def plan (source target : Kind) : Plan :=
  if source == target then ⟨[], true⟩
  else
    match carrierSteps source target with
    | none => ⟨zeroExtension source, false⟩
    | some steps => ⟨zeroExtension source ++ steps ++ (narrowing target).toList.map Step.opcode, true⟩

def Step.effect : Step → StackKind × StackKind
  | .opcode .i2l => (.int, .long)
  | .opcode .i2f => (.int, .float)
  | .opcode .i2d | .uintToDouble => (.int, .double)
  | .opcode .l2i => (.long, .int)
  | .opcode .l2f => (.long, .float)
  | .opcode .l2d | .ulongToDouble => (.long, .double)
  | .opcode .f2i => (.float, .int)
  | .opcode .f2l => (.float, .long)
  | .opcode .f2d => (.float, .double)
  | .opcode .d2i | .doubleToUInt => (.double, .int)
  | .opcode .d2l | .doubleToULong => (.double, .long)
  | .opcode .d2f => (.double, .float)
  | .opcode .i2b | .opcode .i2c | .opcode .i2s | .mask8 | .mask16 => (.int, .int)
  | .mask32 => (.long, .long)

def runSteps : List Step → StackKind → Option StackKind
  | [], kind => some kind
  | step :: rest, kind =>
    if kind == step.effect.1 then runSteps rest step.effect.2 else none

def slotDelta (steps : List Step) : Int :=
  (steps.map fun step => step.effect.2.width - step.effect.1.width).sum

theorem supported_stack_kind_and_width (source target : Kind) :
    (plan source target).supported = true →
    runSteps (plan source target).steps source.stack = some target.stack ∧
    source.stack.width + slotDelta (plan source target).steps = target.stack.width := by
  cases source <;> cases target <;> decide

theorem identity_plan (kind : Kind) : plan kind kind = ⟨[], true⟩ := by
  cases kind <;> rfl

theorem unsupported_legacy_cases (source target : Kind) :
    (plan source target).supported = false ↔
      source ≠ target ∧ (source = .boolean ∨ target = .boolean ∨ source = .unit ∨ target = .unit) := by
  cases source <;> cases target <;> decide

theorem narrowing_suffix (source target : Kind) (op : Opcode) :
    source ≠ target → (plan source target).supported = true → narrowing target = some op →
      (plan source target).steps.getLast? = some (.opcode op) := by
  cases source <;> cases target <;> cases op <;> decide

theorem narrow_unsigned_source_prefix (source target : Kind) :
    source ≠ target → (source = .ubyte ∨ source = .ushort) →
      (plan source target).steps.head? = (zeroExtension source).head? := by
  cases source <;> cases target <;> decide

theorem unsigned_widening_helpers :
    plan .uint .float = ⟨[.uintToDouble, .opcode .d2f], true⟩ ∧
    plan .ulong .float = ⟨[.ulongToDouble, .opcode .d2f], true⟩ ∧
    plan .uint .double = ⟨[.uintToDouble], true⟩ ∧
    plan .ulong .double = ⟨[.ulongToDouble], true⟩ ∧
    plan .float .uint = ⟨[.opcode .f2d, .doubleToUInt], true⟩ ∧
    plan .float .ulong = ⟨[.opcode .f2d, .doubleToULong], true⟩ ∧
    plan .double .uint = ⟨[.doubleToUInt], true⟩ ∧
    plan .double .ulong = ⟨[.doubleToULong], true⟩ ∧
    plan .uint .long = ⟨[.opcode .i2l, .mask32], true⟩ ∧
    plan .uint .ulong = ⟨[.opcode .i2l, .mask32], true⟩ := by
  decide

theorem at_most_two_steps (source target : Kind) : (plan source target).steps.length ≤ 2 := by
  cases source <;> cases target <;> decide

end ParserProofs.JVMNumericConversion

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

namespace ParserProofs.JVMUnsignedConversions

def needsNullCheck (typesDiffer targetNullable sourceReference targetReference
    sourceNullableUnsignedArray targetNullableUnsignedArray : Bool) : Bool :=
  typesDiffer && targetNullable && sourceReference && targetReference &&
    (sourceNullableUnsignedArray || targetNullableUnsignedArray)

inductive TemporaryUse where
  | call (typesDiffer calleeSuspend inlineContinuation : Bool)
  | arrayLoad
  | arrayStore (arrayHasUnsignedName : Bool)
  | print
  | returnValue (inlineContinuation : Bool)

inductive Temporary where
  | unchanged
  | declaredResult
  | boxedArray
  | nullableObject

def temporary (nullableUnsignedArray : Bool) (use : TemporaryUse) : Temporary :=
  if !nullableUnsignedArray then .unchanged else
    match use with
    | .call typesDiffer calleeSuspend inlineContinuation =>
      if calleeSuspend && inlineContinuation then .nullableObject
      else if typesDiffer then .declaredResult
      else .unchanged
    | .arrayLoad => .boxedArray
    | .arrayStore arrayHasUnsignedName => if arrayHasUnsignedName then .unchanged else .boxedArray
    | .print => .nullableObject
    | .returnValue inlineContinuation => if inlineContinuation then .nullableObject else .unchanged

theorem needsNullCheck_iff (typesDiffer targetNullable sourceReference targetReference
    sourceNullableUnsignedArray targetNullableUnsignedArray : Bool) :
    needsNullCheck typesDiffer targetNullable sourceReference targetReference
      sourceNullableUnsignedArray targetNullableUnsignedArray = true ↔
    typesDiffer = true ∧ targetNullable = true ∧ sourceReference = true ∧ targetReference = true ∧
      (sourceNullableUnsignedArray = true ∨ targetNullableUnsignedArray = true) := by
  simp [needsNullCheck, Bool.and_eq_true, Bool.or_eq_true, and_assoc]

theorem otherValuesUnchanged (use : TemporaryUse) : temporary false use = .unchanged := rfl

theorem inlineSuspendResultIsObject (typesDiffer : Bool) :
    temporary true (.call typesDiffer true true) = .nullableObject := rfl

theorem ordinaryCallUsesDeclaredResultExactlyWhenTypesDiffer
    (typesDiffer calleeSuspend inlineContinuation : Bool)
    (ordinary : (calleeSuspend && inlineContinuation) = false) :
    temporary true (.call typesDiffer calleeSuspend inlineContinuation) =
      (if typesDiffer then .declaredResult else .unchanged) := by
  simp [temporary, ordinary]

theorem unsignedArrayStoresKeepTheirValue :
    temporary true (.arrayStore true) = .unchanged := rfl

end ParserProofs.JVMUnsignedConversions
