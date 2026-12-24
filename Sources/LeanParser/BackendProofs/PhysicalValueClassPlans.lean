section

/- Original module: PhysicalTypeLowering. -/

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

end

section

/- Original module: ValueClassConversionPlans. -/

section

namespace ParserProofs.JVMValueClassConversion

inductive Plan where
  | identity
  | box (guardNull : Bool)
  | unbox (guardNull : Bool)
  | ordinary
  deriving DecidableEq, Repr

def plan (sameType sourceHasCarrier targetHasCarrier sourceNullable targetNullable : Bool) : Plan :=
  if sameType then .identity
  else if targetHasCarrier then .box targetNullable
  else if sourceHasCarrier then .unbox sourceNullable
  else .ordinary

theorem same_type (sourceHasCarrier targetHasCarrier sourceNullable targetNullable : Bool) :
    plan true sourceHasCarrier targetHasCarrier sourceNullable targetNullable = .identity := rfl

theorem target_carrier_first (sourceHasCarrier sourceNullable targetNullable : Bool) :
    plan false sourceHasCarrier true sourceNullable targetNullable = .box targetNullable := rfl

theorem source_carrier_without_target (sourceNullable targetNullable : Bool) :
    plan false true false sourceNullable targetNullable = .unbox sourceNullable := rfl

theorem no_carriers (sourceNullable targetNullable : Bool) :
    plan false false false sourceNullable targetNullable = .ordinary := rfl

end ParserProofs.JVMValueClassConversion

end

section

namespace ParserProofs.ValueClassABIConversion

inductive Representation where
  | missing
  | other
  | erased
  | nullableClass
  | referenceClass
  | valueClass
  | nullableUnderlying
  | referenceBacked
  deriving BEq

structure Shape where
  representation : Representation
  classSymbol : UInt32

inductive Direction where
  | box
  | unbox
  deriving DecidableEq

structure Conversion where
  direction : Direction
  classSymbol : UInt32
  deriving DecidableEq

inductive SignatureSource where
  | symbol
  | name
  | runtime
  deriving DecidableEq

def selectReturn (symbol name : Shape) (rawRuntimeResult : Bool) :
    Option (SignatureSource × Shape) :=
  if symbol.representation != .missing then some (.symbol, symbol)
  else if name.representation != .missing then some (.name, name)
  else if rawRuntimeResult then some (.runtime, ⟨.erased, 0⟩)
  else none

private def targetIsBoxed (target : Shape) : Bool :=
  match target.representation with
  | .erased | .nullableClass | .referenceClass => true
  | _ => false

private def sourceIsBoxed (source target : Shape) : Bool :=
  match source.representation with
  | .erased | .nullableClass => true
  | .referenceClass | .valueClass | .nullableUnderlying | .referenceBacked =>
    source.classSymbol != target.classSymbol
  | _ => false

private def box (source target : Shape) (includeReferenceBacked : Bool) : Option Conversion :=
  if (source.representation == .nullableUnderlying
      || (includeReferenceBacked && source.representation == .referenceBacked))
      && targetIsBoxed target then
    some ⟨.box, source.classSymbol⟩
  else none

private def unbox (source target : Shape) (isCopy : Bool) : Option Conversion :=
  let shouldUnbox : Bool :=
    match target.representation with
    | .nullableUnderlying => sourceIsBoxed source target
    | .referenceBacked =>
      if isCopy then sourceIsBoxed source target else source.representation == .erased
    | _ => false
  if shouldUnbox then some ⟨.unbox, target.classSymbol⟩ else none

def planCopy (source target : Shape) : Option Conversion :=
  (box source target true).orElse fun _ => unbox source target true

def planCallResult (symbol name target : Shape) (rawRuntimeResult boxedRuntimeResult : Bool) :
    Option (SignatureSource × Conversion) := do
  if boxedRuntimeResult then none
  else
    let (signature, source) ← selectReturn symbol name rawRuntimeResult
    let conversion ← (unbox source target false).orElse fun _ => box source target false
    return (signature, conversion)

theorem boxed_runtime_result_skips_conversion (symbol name target : Shape) (raw : Bool) :
    planCallResult symbol name target raw true = none := rfl

theorem symbol_signature_wins_even_without_conversion :
    planCallResult ⟨.other, 0⟩ ⟨.erased, 0⟩ ⟨.nullableUnderlying, 7⟩ true false = none := rfl

theorem name_signature_precedes_raw_runtime_fallback :
    planCallResult ⟨.missing, 0⟩ ⟨.nullableUnderlying, 7⟩ ⟨.erased, 0⟩ true false =
      some (.name, ⟨.box, 7⟩) := rfl

theorem raw_runtime_fallback_unboxes_to_the_target_class :
    planCallResult ⟨.missing, 0⟩ ⟨.missing, 0⟩ ⟨.referenceBacked, 8⟩ true false =
      some (.runtime, ⟨.unbox, 8⟩) := rfl

theorem nullable_underlying_reuses_the_copy_boxing_rule :
    planCopy ⟨.nullableUnderlying, 7⟩ ⟨.nullableClass, 7⟩ = some ⟨.box, 7⟩
    ∧ planCallResult ⟨.nullableUnderlying, 7⟩ ⟨.missing, 0⟩ ⟨.nullableClass, 7⟩ false false =
      some (.symbol, ⟨.box, 7⟩) := ⟨rfl, rfl⟩

theorem reference_backed_copy_wraps_its_payload :
    planCopy ⟨.referenceBacked, 8⟩ ⟨.erased, 0⟩ = some ⟨.box, 8⟩ := rfl

theorem reference_backed_call_unboxes_only_erased_returns :
    planCallResult ⟨.erased, 0⟩ ⟨.missing, 0⟩ ⟨.referenceBacked, 8⟩ false false =
      some (.symbol, ⟨.unbox, 8⟩)
    ∧ planCallResult ⟨.nullableClass, 8⟩ ⟨.missing, 0⟩ ⟨.referenceBacked, 8⟩ false false =
      none := ⟨rfl, rfl⟩

theorem direct_raw_return_keeps_its_payload :
    planCallResult ⟨.nullableUnderlying, 7⟩ ⟨.missing, 0⟩ ⟨.nullableUnderlying, 7⟩
      false false = none := rfl

end ParserProofs.ValueClassABIConversion

end

end
