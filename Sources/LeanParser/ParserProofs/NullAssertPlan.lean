namespace ParserProofs

inductive ProbeRoute where
  | skipProbe
  | notnull
  | notnullMsg
  deriving DecidableEq, Repr

inductive NullAssertResultRoute where
  | copyOperand
  | primitiveUnbox
  | valueClassUnbox
  deriving DecidableEq, Repr

structure NullAssertInput where
  probeCannotBeNull : Bool
  hasMessage : Bool
  hasPrimitiveUnbox : Bool
  hasValueClassUnbox : Bool
  deriving DecidableEq, Repr

def probeRoute (input : NullAssertInput) : ProbeRoute :=
  if input.probeCannotBeNull then
    .skipProbe
  else if input.hasMessage then
    .notnullMsg
  else
    .notnull

def resultRoute (input : NullAssertInput) : NullAssertResultRoute :=
  if input.hasPrimitiveUnbox then
    .primitiveUnbox
  else if input.hasValueClassUnbox then
    .valueClassUnbox
  else
    .copyOperand

def encodeNullAssertInput (input : NullAssertInput) : UInt64 :=
  (if input.probeCannotBeNull then 1 else 0) +
  (if input.hasMessage then 2 else 0) +
  (if input.hasPrimitiveUnbox then 4 else 0) +
  (if input.hasValueClassUnbox then 8 else 0)

def decodeNullAssertInput (flags : UInt64) : NullAssertInput := {
  probeCannotBeNull := flags &&& 1 != 0
  hasMessage := flags &&& 2 != 0
  hasPrimitiveUnbox := flags &&& 4 != 0
  hasValueClassUnbox := flags &&& 8 != 0
}

def encodeProbeRoute : ProbeRoute → UInt64
  | .skipProbe => 0
  | .notnull => 1
  | .notnullMsg => 2

def encodeResultRoute : NullAssertResultRoute → UInt64
  | .copyOperand => 0
  | .primitiveUnbox => 1
  | .valueClassUnbox => 2

def encodeNullAssertDecision (input : NullAssertInput) : UInt64 :=
  encodeProbeRoute (probeRoute input) +
  encodeResultRoute (resultRoute input) * 4

theorem non_nullable_operand_skips_probe (input : NullAssertInput)
    (h : input.probeCannotBeNull = true) :
    probeRoute input = .skipProbe := by
  simp [probeRoute, h]

theorem nullable_operand_emits_throwing_probe (input : NullAssertInput)
    (h : input.probeCannotBeNull = false) :
    probeRoute input = .notnull ∨ probeRoute input = .notnullMsg := by
  cases hm : input.hasMessage with
  | true => simp [probeRoute, h, hm]
  | false => simp [probeRoute, h, hm]

theorem message_probe_includes_message (input : NullAssertInput)
    (hp : input.probeCannotBeNull = false) (hm : input.hasMessage = true) :
    probeRoute input = .notnullMsg := by
  simp [probeRoute, hp, hm]

theorem plain_probe_without_message (input : NullAssertInput)
    (hp : input.probeCannotBeNull = false) (hm : input.hasMessage = false) :
    probeRoute input = .notnull := by
  simp [probeRoute, hp, hm]

theorem primitive_unbox_wins (input : NullAssertInput)
    (h : input.hasPrimitiveUnbox = true) :
    resultRoute input = .primitiveUnbox := by
  simp [resultRoute, h]

theorem value_class_unbox_without_primitive (input : NullAssertInput)
    (hp : input.hasPrimitiveUnbox = false) (hv : input.hasValueClassUnbox = true) :
    resultRoute input = .valueClassUnbox := by
  simp [resultRoute, hp, hv]

theorem plain_copy_without_unboxes (input : NullAssertInput)
    (hp : input.hasPrimitiveUnbox = false) (hv : input.hasValueClassUnbox = false) :
    resultRoute input = .copyOperand := by
  simp [resultRoute, hp, hv]

theorem encode_decode_input_roundtrip (input : NullAssertInput) :
    decodeNullAssertInput (encodeNullAssertInput input) = input := by
  cases input with
  | mk c m p v =>
    cases c <;> cases m <;> cases p <;> cases v <;>
      native_decide

end ParserProofs
