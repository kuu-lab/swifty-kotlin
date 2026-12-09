import ParserProofs.JVMValueSemantics

namespace ParserProofs.Runtime.JVMValueSemantics

open ParserProofs.JVMValueSemantics

structure Input where
  method : UInt8
  existingNonSynthetic : UInt8
  carrier : UInt8
  unsignedArray : UInt8

structure Result where
  generate : UInt8
  order : UInt8
  signature : UInt8
  policy : UInt8
  access : UInt16

private def decodeMethod : UInt8 → Method
  | 0 => .equals
  | 1 => .hashCode
  | _ => .toString

private def decodeCarrier : UInt8 → Carrier
  | 1 => .boolean
  | 2 => .int
  | 3 => .long
  | 4 => .float
  | 5 => .double
  | 6 => .byte
  | 7 => .short
  | 8 => .char
  | 9 => .uint
  | 10 => .ulong
  | 11 => .ubyte
  | 12 => .ushort
  | 13 => .string
  | 14 => .primitiveArray
  | 15 => .objectArray
  | 16 => .reference
  | _ => .invalid

private def resultCode : ResultKind → Nat
  | .boolean => 0
  | .int => 1
  | .string => 2

private def bit (enabled : Bool) (value : Nat) : Nat :=
  if enabled then value else 0

/- Bits 0-1 are the JVM result kind. Bits 2-7 record the nullable `other`
   parameter, operator flag, non-synthetic Kotlin metadata and MethodParameters
   emission exactly as the Swift classfile writer consumes them. -/
private def encodeSignature (signature : SignaturePlan) : UInt8 :=
  UInt8.ofNat (
    resultCode signature.result +
    bit signature.hasAnyParameter 4 +
    bit signature.parameterNamedOther 8 +
    bit signature.kotlinParameterNullable 16 +
    bit signature.isOperator 32 +
    bit signature.nonSynthetic 64 +
    bit signature.javaParameterMetadata 128)

private def equalityCode : EqualityPolicy → Nat
  | .direct => 1
  | .floatCompare => 2
  | .doubleCompare => 3

private def hashCode : HashPolicy → Nat
  | .primitiveArray => 1
  | .objectArray => 2
  | .primitiveSigned => 3
  | .primitiveUnsigned => 4
  | .objects => 5

private def renderCode : RenderPolicy → Nat
  | .primitiveArray => 1
  | .objectArray => 2
  | .appendBoolean => 3
  | .appendInt => 4
  | .appendLong => 5
  | .appendFloat => 6
  | .appendDouble => 7
  | .appendChar => 8
  | .appendString => 9
  | .appendObject => 10

private def encodePolicy : Policy → UInt8
  | .equality plan => UInt8.ofNat (equalityCode plan)
  | .hash plan => UInt8.ofNat (hashCode plan)
  | .render plan => UInt8.ofNat (renderCode plan)

-- @describe scalar
def run (input : Input) : Result :=
  let method := decodeMethod input.method
  let decision := ParserProofs.JVMValueSemantics.decide method (input.existingNonSynthetic != 0) (decodeCarrier input.carrier) (input.unsignedArray != 0)
  { generate := if decision.generate then 1 else 0
    order := UInt8.ofNat decision.order
    signature := encodeSignature decision.signature
    policy := encodePolicy decision.policy
    access := UInt16.ofNat decision.signature.access }

theorem generated_equals_signature_encoding :
    (run ⟨0, 0, 2, 0⟩).generate = 1 ∧
    (run ⟨0, 0, 2, 0⟩).order = 0 ∧
    (run ⟨0, 0, 2, 0⟩).signature = 252 ∧
    (run ⟨0, 0, 2, 0⟩).access = 0x11 := by
  native_decide

theorem existing_member_suppresses_encoded_generation :
    (run ⟨1, 1, 2, 0⟩).generate = 0 := rfl

theorem unsigned_array_keeps_array_hash_but_renders_as_object :
    (run ⟨1, 0, 14, 1⟩).policy = 1 ∧
    (run ⟨2, 0, 14, 1⟩).policy = 10 := by
  constructor <;> rfl

end ParserProofs.Runtime.JVMValueSemantics
