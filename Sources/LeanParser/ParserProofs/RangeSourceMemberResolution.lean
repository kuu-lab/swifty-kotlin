namespace ParserProofs.RangeSourceMemberResolution

inductive ReceiverKind where
  | intRange | longRange | charRange | uintRange | ulongRange
  | intProgression | longProgression | charProgression | uintProgression | ulongProgression
  | iterable | list | set | collection | map | sequence | string | charSequence
  deriving DecidableEq, Repr

inductive PrimitiveType where
  | none | int | long | uint | ulong
  deriving DecidableEq, Repr

def encodeReceiverKind : ReceiverKind → UInt8
  | .intRange => 1
  | .longRange => 2
  | .charRange => 3
  | .uintRange => 4
  | .ulongRange => 5
  | .intProgression => 6
  | .longProgression => 7
  | .charProgression => 8
  | .uintProgression => 9
  | .ulongProgression => 10
  | .iterable => 11
  | .list => 12
  | .set => 13
  | .collection => 14
  | .map => 15
  | .sequence => 16
  | .string => 17
  | .charSequence => 18

def decodeReceiverKind : UInt8 → Option ReceiverKind
  | 1 => some .intRange
  | 2 => some .longRange
  | 3 => some .charRange
  | 4 => some .uintRange
  | 5 => some .ulongRange
  | 6 => some .intProgression
  | 7 => some .longProgression
  | 8 => some .charProgression
  | 9 => some .uintProgression
  | 10 => some .ulongProgression
  | 11 => some .iterable
  | 12 => some .list
  | 13 => some .set
  | 14 => some .collection
  | 15 => some .map
  | 16 => some .sequence
  | 17 => some .string
  | 18 => some .charSequence
  | _ => none

def decodePrimitiveType : UInt8 → PrimitiveType
  | 1 => .int
  | 2 => .long
  | 3 => .uint
  | 4 => .ulong
  | _ => .none

def markerKind
    (hasClassType : Bool)
    (nominalKind : Option ReceiverKind)
    (isRangeExpr allowSyntacticRangeExpression isFloatingPointRangeExpr : Bool)
    (isCharRangeExpr isULongRangeExpr isUIntRangeExpr : Bool)
    (primitiveType : PrimitiveType) : Option ReceiverKind :=
  if hasClassType then
    nominalKind
  else if !(isRangeExpr || allowSyntacticRangeExpression) then
    none
  else if isFloatingPointRangeExpr then
    none
  else if isCharRangeExpr then
    some .charRange
  else if isULongRangeExpr || primitiveType == .ulong then
    some .ulongRange
  else if isUIntRangeExpr || primitiveType == .uint then
    some .uintRange
  else if primitiveType == .long then
    some .longRange
  else if primitiveType == .int then
    some .intRange
  else
    none

def memberCallReceiverKind (kind : Option ReceiverKind) (isDownTo : Bool) : Option ReceiverKind :=
  if !isDownTo then kind else
    match kind with
    | some .intRange => some .intProgression
    | some .longRange => some .longProgression
    | some .charRange => some .charProgression
    | some .uintRange => some .uintProgression
    | some .ulongRange => some .ulongProgression
    | _ => kind

def isRangeBoxKind : ReceiverKind → Bool
  | .intRange | .longRange | .charRange | .uintRange | .ulongRange
  | .intProgression | .longProgression | .charProgression | .uintProgression | .ulongProgression => true
  | _ => false

def lookupTypeKind (kind : Option ReceiverKind) : Option ReceiverKind :=
  match kind with
  | some receiverKind =>
    if isRangeBoxKind receiverKind then some receiverKind else none
  | none => none


theorem decode_encode_receiver_kind (kind : ReceiverKind) :
    decodeReceiverKind (encodeReceiverKind kind) = some kind := by
  cases kind <;> rfl

theorem class_type_uses_nominal_kind_first
    (nominalKind : Option ReceiverKind)
    (isRangeExpr allowSyntacticRangeExpression isFloatingPointRangeExpr : Bool)
    (isCharRangeExpr isULongRangeExpr isUIntRangeExpr : Bool)
    (primitiveType : PrimitiveType) :
    markerKind true nominalKind isRangeExpr allowSyntacticRangeExpression isFloatingPointRangeExpr
      isCharRangeExpr isULongRangeExpr isUIntRangeExpr primitiveType = nominalKind := rfl

theorem user_defined_class_disables_syntactic_fallback
    (isRangeExpr allowSyntacticRangeExpression isFloatingPointRangeExpr : Bool)
    (isCharRangeExpr isULongRangeExpr isUIntRangeExpr : Bool)
    (primitiveType : PrimitiveType) :
    markerKind true none isRangeExpr allowSyntacticRangeExpression isFloatingPointRangeExpr
      isCharRangeExpr isULongRangeExpr isUIntRangeExpr primitiveType = none := rfl

theorem scalar_fallback_requires_range_evidence (primitiveType : PrimitiveType) :
    markerKind false none false false false false false false primitiveType = none ∧
    markerKind false none false true false false false false primitiveType =
      markerKind false none true false false false false false primitiveType := by
  cases primitiveType <;> native_decide

theorem floating_point_scalar_fallback_is_rejected (primitiveType : PrimitiveType) :
    markerKind false none true false true false false false primitiveType = none := by
  cases primitiveType <;> native_decide

theorem unsigned_markers_precede_signed_primitive_types :
    markerKind false none true false false false true false .int = some .ulongRange ∧
    markerKind false none true false false false false true .long = some .uintRange := by
  native_decide

theorem signed_primitive_fallback_order :
    markerKind false none true false false false false false .long = some .longRange ∧
    markerKind false none true false false false false false .int = some .intRange := by
  native_decide

theorem downTo_maps_ranges_to_progressions :
    memberCallReceiverKind (some .intRange) true = some .intProgression ∧
    memberCallReceiverKind (some .longRange) true = some .longProgression ∧
    memberCallReceiverKind (some .charRange) true = some .charProgression ∧
    memberCallReceiverKind (some .uintRange) true = some .uintProgression ∧
    memberCallReceiverKind (some .ulongRange) true = some .ulongProgression := by
  native_decide

theorem downTo_leaves_progressions_and_absent_kinds_unchanged :
    memberCallReceiverKind (some .intProgression) true = some .intProgression ∧
    memberCallReceiverKind none true = none ∧
    memberCallReceiverKind (some .intRange) false = some .intRange := by
  native_decide

theorem lookup_type_accepts_range_boxes_and_rejects_collection_kinds :
    lookupTypeKind (some .intRange) = some .intRange ∧
    lookupTypeKind (some .ulongProgression) = some .ulongProgression ∧
    lookupTypeKind (some .iterable) = none ∧
    lookupTypeKind (some .list) = none ∧
    lookupTypeKind none = none := by
  native_decide

end ParserProofs.RangeSourceMemberResolution
