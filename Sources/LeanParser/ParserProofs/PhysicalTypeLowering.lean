namespace ParserProofs

inductive PhysicalRepr where
  | int64Scalar
  | stringStructAggregate
  deriving DecidableEq, Repr

def physicalRepr (isStringStruct : Bool) : PhysicalRepr :=
  if isStringStruct then .stringStructAggregate else .int64Scalar

def usesIntegerZero (isStringStruct : Bool) : Bool :=
  physicalRepr isStringStruct == .int64Scalar

inductive StringField where
  | data
  | length
  | byteCount
  | hash
  deriving DecidableEq, Repr

def fieldIndex : StringField → Nat
  | .data => 0
  | .length => 1
  | .byteCount => 2
  | .hash => 3

def fieldIsPointer : StringField → Bool
  | .data => true
  | _ => false

def fieldWidthBits : StringField → Nat
  | .data => 64
  | .length => 64
  | .byteCount => 64
  | .hash => 64

def stringFieldCount : Nat := 4

def encodeRepr : PhysicalRepr → UInt64
  | .int64Scalar => 0
  | .stringStructAggregate => 1

def encodeField : StringField → UInt64
  | .data => 0
  | .length => 1
  | .byteCount => 2
  | .hash => 3

theorem string_struct_uses_aggregate :
    physicalRepr true = .stringStructAggregate := rfl

theorem other_uses_int64_scalar :
    physicalRepr false = .int64Scalar := rfl

theorem aggregate_zero_is_not_integer :
    usesIntegerZero true = false := rfl

theorem int64_scalar_zero_is_integer :
    usesIntegerZero false = true := rfl

theorem field_order_data_first :
    fieldIndex .data = 0 := rfl

theorem field_order_length_second :
    fieldIndex .length = 1 := rfl

theorem field_order_byteCount_third :
    fieldIndex .byteCount = 2 := rfl

theorem field_order_hash_fourth :
    fieldIndex .hash = 3 := rfl

theorem field_order_strictly_increasing :
    fieldIndex .data < fieldIndex .length ∧
      fieldIndex .length < fieldIndex .byteCount ∧
        fieldIndex .byteCount < fieldIndex .hash := by
  exact ⟨by decide, by decide, by decide⟩

theorem all_fields_within_count (field : StringField) :
    fieldIndex field < stringFieldCount := by
  cases field <;> decide

theorem only_data_is_pointer (field : StringField) :
    fieldIsPointer field = true ↔ field = .data := by
  cases field <;> simp [fieldIsPointer]

theorem all_fields_64bit (field : StringField) :
    fieldWidthBits field = 64 := by
  cases field <;> rfl

end ParserProofs
