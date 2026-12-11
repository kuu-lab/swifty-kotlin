import ParserProofs.JVMNumeric

set_option warningAsError true

namespace ParserProofs.Runtime.JVMBitIntrinsics

inductive Origin where
  | synthetic | bundledStdlib | residualStdlib | user | classpath
  deriving DecidableEq

inductive PrimitiveReceiver where
  | other | float | double
  deriving DecidableEq

inductive Intrinsic where
  | floatToRawIntBits | floatToIntBits
  | doubleToRawLongBits | doubleToLongBits
  | intBitsToFloat | longBitsToDouble
  deriving DecidableEq

def select (callee : String) (calleeParts : Nat) (origin : Origin)
    (receiver : PrimitiveReceiver) (companion : String) (companionParts : Nat)
    (argumentCount : Nat) (spread : Bool) : Option Intrinsic :=
  if calleeParts != 2 then none
  else match origin with
    | .user | .classpath => none
    | .synthetic | .bundledStdlib | .residualStdlib =>
      match argumentCount, spread with
      | 0, false =>
        match receiver with
        | .float =>
          if callee == "kotlin.toRawBits" then some .floatToRawIntBits
          else if callee == "kotlin.toBits" then some .floatToIntBits else none
        | .double =>
          if callee == "kotlin.toRawBits" then some .doubleToRawLongBits
          else if callee == "kotlin.toBits" then some .doubleToLongBits else none
        | .other => none
      | 1, false =>
        if callee != "kotlin.fromBits" || companionParts != 3 then none
        else if companion == "kotlin.Float.Companion" then some .intBitsToFloat
        else if companion == "kotlin.Double.Companion" then some .longBitsToDouble
        else none
      | _, _ => none

theorem userNeverSelected (callee companion : String) (calleeParts companionParts argumentCount : Nat)
    (receiver : PrimitiveReceiver) (spread : Bool) :
    select callee calleeParts .user receiver companion companionParts argumentCount spread = none := by
  simp [select]

theorem classpathNeverSelected (callee companion : String) (calleeParts companionParts argumentCount : Nat)
    (receiver : PrimitiveReceiver) (spread : Bool) :
    select callee calleeParts .classpath receiver companion companionParts argumentCount spread = none := by
  simp [select]

theorem spreadNeverSelected (callee companion : String) (calleeParts companionParts argumentCount : Nat)
    (origin : Origin) (receiver : PrimitiveReceiver) :
    select callee calleeParts origin receiver companion companionParts argumentCount true = none := by
  cases origin <;> cases argumentCount <;> simp [select]
  all_goals split <;> rfl

example : select "kotlin.toRawBits" 2 .bundledStdlib .float "" 0 0 false = some .floatToRawIntBits := by decide
example : select "kotlin.toBits" 2 .bundledStdlib .float "" 0 0 false = some .floatToIntBits := by decide
example : select "kotlin.toRawBits" 2 .residualStdlib .double "" 0 0 false = some .doubleToRawLongBits := by decide
example : select "kotlin.toBits" 2 .residualStdlib .double "" 0 0 false = some .doubleToLongBits := by decide
example : select "kotlin.fromBits" 2 .residualStdlib .other "kotlin.Float.Companion" 3 1 false = some .intBitsToFloat := by decide
example : select "kotlin.fromBits" 2 .synthetic .other "kotlin.Double.Companion" 3 1 false = some .longBitsToDouble := by decide
example : select "kotlin.fromBits" 2 .residualStdlib .other "other.Float.Companion" 3 1 false = none := by decide
example : select "kotlin.toBits" 1 .bundledStdlib .float "" 0 0 false = none := by decide
example : select "ext.toBits" 2 .residualStdlib .float "" 0 0 false = none := by decide

@[export kswiftk_lean_jvm_select_bit_intrinsic]
def run (callee : String) (calleeParts : USize) (origin receiver : UInt8)
    (companion : String) (companionParts argumentCount : USize) (spread : Bool) : UInt8 :=
  let origin := match origin with
    | 0 => Origin.synthetic
    | 1 => .bundledStdlib
    | 2 => .residualStdlib
    | 3 => .user
    | _ => .classpath
  let receiver := match receiver with
    | 1 => PrimitiveReceiver.float
    | 2 => .double
    | _ => .other
  match select callee calleeParts.toNat origin receiver companion companionParts.toNat argumentCount.toNat spread with
  | none => 0
  | some .floatToRawIntBits => 1
  | some .floatToIntBits => 2
  | some .doubleToRawLongBits => 3
  | some .doubleToLongBits => 4
  | some .intBitsToFloat => 5
  | some .longBitsToDouble => 6

end ParserProofs.Runtime.JVMBitIntrinsics

/-
Record-shaped JVM numeric conversion plan for the generated scalar binding.
-/

namespace ParserProofs.Runtime.JVMNumericConversion

open ParserProofs.JVMNumericConversion
open ParserProofs.GeneratedEnumCodes

structure Input where
  sourceTag : UInt8
  targetTag : UInt8

structure Result where
  plan : UInt32

def decodeKind : UInt8 → Option Kind := JVMNumericKind.ofCode

def stepByte : Step → UInt8
  | .opcode op => op.byte
  | .mask8 => 1
  | .mask16 => 2
  | .mask32 => 3
  | .uintToDouble => 4
  | .ulongToDouble => 5
  | .doubleToUInt => 6
  | .doubleToULong => 7

-- @describe scalar ParserProofs.Runtime.JVMNumericConversion.run
def run (input : Input) : Result :=
  match decodeKind input.sourceTag, decodeKind input.targetTag with
  | some source, some target =>
    let result := plan source target
    let steps : UInt32 := result.steps.foldr
      (fun step (rest : UInt32) => (rest <<< (8 : UInt32)) ||| (stepByte step).toUInt32) 0
    ⟨(steps <<< (8 : UInt32)) ||| (if result.supported then (1 : UInt32) else 0)⟩
  | _, _ => ⟨0xFFFFFFFF⟩

end ParserProofs.Runtime.JVMNumericConversion

/-
Record-shaped JVM narrowing opcode selection for the generated scalar binding.
-/

namespace ParserProofs.Runtime.JVMNarrowingOpcode

open ParserProofs.JVMNumericConversion
open ParserProofs.Runtime.JVMNumericConversion

structure Input where
  tag : UInt8

structure Result where
  opcode : UInt8

-- @describe scalar ParserProofs.Runtime.JVMNarrowingOpcode.run
def run (input : Input) : Result :=
  ⟨((decodeKind input.tag).bind narrowing |>.map Opcode.byte).getD 0⟩

end ParserProofs.Runtime.JVMNarrowingOpcode

/-
Record-shaped nullable floating equality decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.JVMNullableFloatingEquality

open ParserProofs.JVMNullableFloatingEquality

structure Input where
  operatorCode : UInt8
  leftShape : UInt8
  rightShape : UInt8

structure Result where
  route : UInt8
  floatingTag : UInt8
  inverted : UInt8

private def decodeOperator : UInt8 → Option EqualityOperator
  | 6 => some .equal
  | 7 => some .notEqual
  | _ => some .nonEquality

private def decodeShape : UInt8 → Option OperandShape
  | 0 => some .primitiveFloat
  | 1 => some .primitiveDouble
  | 2 => some .floatWrapper
  | 3 => some .doubleWrapper
  | 4 => some .otherPrimitive
  | 5 => some .otherReference
  | _ => none

private def routeCode : EqualityRoute → UInt8
  | .fallback => 0
  | .nullableIEEE => 1

private def kindCode : Option FloatingKind → UInt8
  | some .float => 0
  | some .double => 1
  | none => 255

-- @describe scalar ParserProofs.Runtime.JVMNullableFloatingEquality.run
def run (input : Input) : Result :=
  match decodeOperator input.operatorCode, decodeShape input.leftShape, decodeShape input.rightShape with
  | some op, some left, some right =>
    let decision := decide op left right
    ⟨routeCode decision.route, kindCode decision.kind, if decision.inverted then 1 else 0⟩
  | _, _, _ => ⟨0, 255, 0⟩

end ParserProofs.Runtime.JVMNullableFloatingEquality

/-
Record-shaped JVM scalar constant selection for the generated word binding.

The byte array input carries the receiver fully qualified name and the
member name in one self-describing frame:

- 4 bytes big-endian component count `n`,
- then `n` components, each a 4-byte big-endian length followed by that
  many UTF-8 bytes,
- then the remaining bytes, which are the member name.

Length-prefix framing is injective for every input, so byte-exact matching
inside Lean never confuses component boundaries, even for backticked
identifiers containing separator-like characters. The companion stripping,
qualified-name matching and constant selection all happen in
`ParserProofs.JVMScalarConstant`; this wrapper only decodes the frame and
encodes the plan. A malformed frame cannot be a constant, so it decodes
to the empty answer.

Output words: `form` (0 = no constant, 1 = int32, 2 = long64, 3 = float32,
4 = double64), `typeTag` (the primitive tags shared with
`Runtime.JVMNumericConversion`), and the raw constant `bits`.
-/

namespace ParserProofs.Runtime.JVMScalarConstant

open ParserProofs.JVMScalarConstant
open ParserProofs.GeneratedEnumCodes

structure Input where
  bytes : ByteArray
  nonUserOrigin : Bool

structure Result where
  form : UInt8
  typeTag : UInt8
  bits : UInt64
  deriving DecidableEq

/-- Big-endian unsigned 32-bit read at the head of the byte list. -/
def readU32BE : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: rest =>
    some (b0.toNat * 16777216 + b1.toNat * 65536 + b2.toNat * 256 + b3.toNat, rest)
  | _ => none

/-- Read `count` length-prefixed components, returning them in order with
the unconsumed tail. -/
def readComponents (count : Nat) (bytes : List UInt8) : Option (List (List UInt8) × List UInt8) :=
  match count with
  | 0 => some ([], bytes)
  | count + 1 =>
    match readU32BE bytes with
    | none => none
    | some (size, rest) =>
      if rest.length < size then none
      else
        let component := rest.take size
        match readComponents count (rest.drop size) with
        | none => none
        | some (components, tail) => some (component :: components, tail)
termination_by count

/-- Decode the frame into the receiver components and the member name. -/
def decodeFrame (bytes : List UInt8) : Option (List (List UInt8) × List UInt8) :=
  match readU32BE bytes with
  | none => none
  | some (count, rest) =>
    match readComponents count rest with
    | none => none
    | some (components, member) => some (components, member)

def formTag : Form → UInt8
  | .int32 => 1
  | .long64 => 2
  | .float32 => 3
  | .double64 => 4

/-- Primitive tags shared with `Runtime.JVMNumericConversion.decodeKind`. -/
def primitiveTag : Primitive → UInt8
  | .int => JVMNumericKind.transportCode .int
  | .long => JVMNumericKind.transportCode .long
  | .float => JVMNumericKind.transportCode .float
  | .double => JVMNumericKind.transportCode .double
  | .byte => JVMNumericKind.transportCode .byte
  | .short => JVMNumericKind.transportCode .short
  | .char => JVMNumericKind.transportCode .char
  | .uint => JVMNumericKind.transportCode .uint
  | .ulong => JVMNumericKind.transportCode .ulong
  | .ubyte => JVMNumericKind.transportCode .ubyte
  | .ushort => JVMNumericKind.transportCode .ushort

-- @describe word ParserProofs.Runtime.JVMScalarConstant.run
def run (input : Input) : Result :=
  match decodeFrame input.bytes.toList with
  | none => ⟨0, 0, 0⟩
  | some (components, member) =>
    match selectConstant components member input.nonUserOrigin with
    | some plan => ⟨formTag plan.form, primitiveTag plan.type, plan.bits⟩
    | none => ⟨0, 0, 0⟩

end ParserProofs.Runtime.JVMScalarConstant

namespace ParserProofs.Runtime.JVMUnsignedCopy

structure Input where
  typesDiffer : UInt8
  targetNullable : UInt8
  sourceReference : UInt8
  targetReference : UInt8
  sourceNullableUnsignedArray : UInt8
  targetNullableUnsignedArray : UInt8

structure Result where
  nullCheck : UInt8

-- @describe scalar ParserProofs.Runtime.JVMUnsignedCopy.run
def run (input : Input) : Result :=
  if JVMUnsignedConversions.needsNullCheck
      (input.typesDiffer != 0) (input.targetNullable != 0)
      (input.sourceReference != 0) (input.targetReference != 0)
      (input.sourceNullableUnsignedArray != 0) (input.targetNullableUnsignedArray != 0)
  then ⟨1⟩ else ⟨0⟩

end ParserProofs.Runtime.JVMUnsignedCopy

namespace ParserProofs.Runtime.JVMUnsignedTemporary

structure Input where
  use : UInt8
  nullableUnsignedArray : UInt8
  typesDiffer : UInt8
  calleeSuspend : UInt8
  inlineContinuation : UInt8
  arrayHasUnsignedName : UInt8

structure Result where
  tag : UInt8

private def decodeUse (input : Input) : Option JVMUnsignedConversions.TemporaryUse :=
  match input.use.toNat with
  | 0 => some (.call (input.typesDiffer != 0) (input.calleeSuspend != 0) (input.inlineContinuation != 0))
  | 1 => some .arrayLoad
  | 2 => some (.arrayStore (input.arrayHasUnsignedName != 0))
  | 3 => some .print
  | 4 => some (.returnValue (input.inlineContinuation != 0))
  | _ => none

-- @describe scalar ParserProofs.Runtime.JVMUnsignedTemporary.run
def run (input : Input) : Result :=
  match decodeUse input with
  | none => ⟨255⟩
  | some use =>
    match JVMUnsignedConversions.temporary (input.nullableUnsignedArray != 0) use with
    | .unchanged => ⟨0⟩
    | .declaredResult => ⟨1⟩
    | .boxedArray => ⟨2⟩
    | .nullableObject => ⟨3⟩

end ParserProofs.Runtime.JVMUnsignedTemporary
