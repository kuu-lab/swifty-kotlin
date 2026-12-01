set_option warningAsError true

namespace ParserProofs.ValueClassReadPlan

inductive ReadAction where
  | keepRuntimeRead
  | copyNullableUnderlyingRawPayload
  | normalizePrimitivePayload
  | unboxNullableReferenceBox
  | copyPayload
deriving Repr, DecidableEq

structure Input where
  executingConstructorThis : Bool
  valueClassReceiver : Bool
  nullableUnderlyingReceiver : Bool
  nullableUnderlyingRepresentation : Bool
  primitivePayloadUnbox : Bool
  nullableReferenceBackedReceiver : Bool
  nonNullValueClassReceiver : Bool
  receiverAlreadyRawPayload : Bool
deriving Repr, DecidableEq

def readAction (input : Input) : ReadAction :=
  if input.executingConstructorThis || !input.valueClassReceiver || input.nullableUnderlyingReceiver then
    .keepRuntimeRead
  else if input.nullableUnderlyingRepresentation then
    .copyNullableUnderlyingRawPayload
  else if input.primitivePayloadUnbox then
    .normalizePrimitivePayload
  else if input.nullableReferenceBackedReceiver then
    .unboxNullableReferenceBox
  else
    .copyPayload

def usesZeroClassID (input : Input) : Bool :=
  readAction input == .normalizePrimitivePayload && input.receiverAlreadyRawPayload

def marksRawPayload (input : Input) : Bool :=
  readAction input == .copyNullableUnderlyingRawPayload ||
    (readAction input == .copyPayload && input.nonNullValueClassReceiver)

theorem executing_constructor_this_keeps_runtime_read (input : Input)
    (executing : input.executingConstructorThis = true) :
    readAction input = .keepRuntimeRead := by
  simp [readAction, executing]

theorem non_value_class_receiver_keeps_runtime_read (input : Input)
    (notValueClass : input.valueClassReceiver = false) :
    readAction input = .keepRuntimeRead := by
  simp [readAction, notValueClass]

theorem nullable_underlying_receiver_keeps_runtime_read (input : Input)
    (nullableReceiver : input.nullableUnderlyingReceiver = true) :
    readAction input = .keepRuntimeRead := by
  simp [readAction, nullableReceiver]

theorem nullable_underlying_representation_copies_raw_payload (input : Input)
    (valid : input.executingConstructorThis = false)
    (valueClass : input.valueClassReceiver = true)
    (notNullableReceiver : input.nullableUnderlyingReceiver = false)
    (nullableRepresentation : input.nullableUnderlyingRepresentation = true) :
    readAction input = .copyNullableUnderlyingRawPayload := by
  simp [readAction, valid, valueClass, notNullableReceiver, nullableRepresentation]

theorem primitive_payload_is_normalized_before_reference_unbox (input : Input)
    (valid : input.executingConstructorThis = false)
    (valueClass : input.valueClassReceiver = true)
    (notNullableReceiver : input.nullableUnderlyingReceiver = false)
    (notNullableRepresentation : input.nullableUnderlyingRepresentation = false)
    (primitive : input.primitivePayloadUnbox = true) :
    readAction input = .normalizePrimitivePayload := by
  simp [readAction, valid, valueClass, notNullableReceiver, notNullableRepresentation, primitive]

theorem nullable_reference_box_is_unboxed_before_copy (input : Input)
    (valid : input.executingConstructorThis = false)
    (valueClass : input.valueClassReceiver = true)
    (notNullableReceiver : input.nullableUnderlyingReceiver = false)
    (notNullableRepresentation : input.nullableUnderlyingRepresentation = false)
    (notPrimitive : input.primitivePayloadUnbox = false)
    (referenceBacked : input.nullableReferenceBackedReceiver = true) :
    readAction input = .unboxNullableReferenceBox := by
  simp [readAction, valid, valueClass, notNullableReceiver, notNullableRepresentation,
    notPrimitive, referenceBacked]

theorem plain_value_payload_is_copied (input : Input)
    (valid : input.executingConstructorThis = false)
    (valueClass : input.valueClassReceiver = true)
    (notNullableReceiver : input.nullableUnderlyingReceiver = false)
    (notNullableRepresentation : input.nullableUnderlyingRepresentation = false)
    (notPrimitive : input.primitivePayloadUnbox = false)
    (notReferenceBacked : input.nullableReferenceBackedReceiver = false) :
    readAction input = .copyPayload := by
  simp [readAction, valid, valueClass, notNullableReceiver, notNullableRepresentation,
    notPrimitive, notReferenceBacked]

theorem zero_class_id_only_for_raw_primitive_normalization (input : Input) :
    usesZeroClassID input = true →
      readAction input = .normalizePrimitivePayload ∧ input.receiverAlreadyRawPayload = true := by
  intro usesZero
  simp [usesZeroClassID] at usesZero
  exact usesZero

theorem nullable_underlying_copy_marks_raw_payload (input : Input)
    (action : readAction input = .copyNullableUnderlyingRawPayload) :
    marksRawPayload input = true := by
  simp [marksRawPayload, action]

theorem nonnull_plain_copy_marks_raw_payload (input : Input)
    (action : readAction input = .copyPayload)
    (nonNull : input.nonNullValueClassReceiver = true) :
    marksRawPayload input = true := by
  simp [marksRawPayload, action, nonNull]

def encodeAction : ReadAction → UInt64
  | .keepRuntimeRead => 0
  | .copyNullableUnderlyingRawPayload => 1
  | .normalizePrimitivePayload => 2
  | .unboxNullableReferenceBox => 3
  | .copyPayload => 4

def encodeInput (input : Input) : UInt64 :=
  (if input.executingConstructorThis then 1 else 0) +
  (if input.valueClassReceiver then 2 else 0) +
  (if input.nullableUnderlyingReceiver then 4 else 0) +
  (if input.nullableUnderlyingRepresentation then 8 else 0) +
  (if input.primitivePayloadUnbox then 16 else 0) +
  (if input.nullableReferenceBackedReceiver then 32 else 0) +
  (if input.nonNullValueClassReceiver then 64 else 0) +
  (if input.receiverAlreadyRawPayload then 128 else 0)

def decodeInput (flags : UInt64) : Input :=
  { executingConstructorThis := flags &&& 1 != 0
    valueClassReceiver := flags &&& 2 != 0
    nullableUnderlyingReceiver := flags &&& 4 != 0
    nullableUnderlyingRepresentation := flags &&& 8 != 0
    primitivePayloadUnbox := flags &&& 16 != 0
    nullableReferenceBackedReceiver := flags &&& 32 != 0
    nonNullValueClassReceiver := flags &&& 64 != 0
    receiverAlreadyRawPayload := flags &&& 128 != 0 }

def encodePlan (input : Input) : UInt64 :=
  encodeAction (readAction input) + (if usesZeroClassID input then 8 else 0)

end ParserProofs.ValueClassReadPlan
