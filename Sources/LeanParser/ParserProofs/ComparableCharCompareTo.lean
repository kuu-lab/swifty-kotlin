set_option warningAsError true

namespace ParserProofs.ComparableCharCompareTo

inductive ReceiverShape where
  | other
  | directName
  | nullAssertedName
  deriving DecidableEq, Repr

inductive RewriteRoute where
  | fallback
  | directPrimitiveCompare
  | nullMergedPrimitiveCompare
  deriving DecidableEq, Repr

structure Facts where
  singleArgument : Bool
  compareToName : Bool
  knownComparableCallee : Bool
  receiverShape : ReceiverShape
  receiverNonEscaping : Bool
  safeCall : Bool
  receiverNullable : Bool
  deriving DecidableEq, Repr

def receiverEligible (shape : ReceiverShape) (nonEscaping : Bool) : Bool :=
  match shape with
  | .other => false
  | .directName => nonEscaping
  | .nullAssertedName => nonEscaping

def eligible (facts : Facts) : Bool :=
  facts.singleArgument &&
    facts.compareToName &&
    facts.knownComparableCallee &&
    receiverEligible facts.receiverShape facts.receiverNonEscaping

def route (facts : Facts) : RewriteRoute :=
  if !eligible facts then
    .fallback
  else if facts.safeCall then
    .nullMergedPrimitiveCompare
  else
    .directPrimitiveCompare

def unwrapReceiver (facts : Facts) : Bool :=
  match route facts with
  | .nullMergedPrimitiveCompare => facts.receiverNullable
  | _ => false

def usesNullableResult (facts : Facts) : Bool :=
  match route facts with
  | .nullMergedPrimitiveCompare => true
  | _ => false

def defersArgumentEvaluation (facts : Facts) : Bool :=
  match route facts with
  | .nullMergedPrimitiveCompare => true
  | _ => false

def receiverShapeCode : ReceiverShape → Nat
  | .other => 0
  | .directName => 1
  | .nullAssertedName => 2

def receiverShapeFromCode : Nat → ReceiverShape
  | 1 => .directName
  | 2 => .nullAssertedName
  | _ => .other

def routeCode : RewriteRoute → Nat
  | .fallback => 0
  | .directPrimitiveCompare => 1
  | .nullMergedPrimitiveCompare => 2

theorem receiver_shape_code_roundtrip (shape : ReceiverShape) :
    receiverShapeFromCode (receiverShapeCode shape) = shape := by
  cases shape <;> rfl

theorem ineligible_call_falls_back (facts : Facts)
    (h : eligible facts = false) :
    route facts = .fallback := by
  simp [route, h]

theorem eligible_normal_call_rewrites_direct (facts : Facts)
    (h : eligible facts = true) (safe : facts.safeCall = false) :
    route facts = .directPrimitiveCompare := by
  simp [route, h, safe]

theorem eligible_safe_call_rewrites_null_merged (facts : Facts)
    (h : eligible facts = true) (safe : facts.safeCall = true) :
    route facts = .nullMergedPrimitiveCompare := by
  simp [route, h, safe]

theorem fallback_disables_nullable_controls (facts : Facts)
    (h : route facts = .fallback) :
    unwrapReceiver facts = false ∧ usesNullableResult facts = false ∧
      defersArgumentEvaluation facts = false := by
  simp [unwrapReceiver, usesNullableResult, defersArgumentEvaluation, h]

theorem direct_rewrite_disables_nullable_controls (facts : Facts)
    (h : route facts = .directPrimitiveCompare) :
    unwrapReceiver facts = false ∧ usesNullableResult facts = false ∧
      defersArgumentEvaluation facts = false := by
  simp [unwrapReceiver, usesNullableResult, defersArgumentEvaluation, h]

theorem null_merged_rewrite_controls_nullable_result_and_argument_timing (facts : Facts)
    (h : route facts = .nullMergedPrimitiveCompare) :
    usesNullableResult facts = true ∧ defersArgumentEvaluation facts = true := by
  simp [usesNullableResult, defersArgumentEvaluation, h]

theorem null_merged_unwraps_exactly_nullable_receivers (facts : Facts)
    (h : route facts = .nullMergedPrimitiveCompare) :
    unwrapReceiver facts = facts.receiverNullable := by
  simp [unwrapReceiver, h]

theorem other_receiver_is_never_eligible (facts : Facts)
    (shape : facts.receiverShape = .other) :
    eligible facts = false := by
  cases facts with
  | mk single compare known receiverShape nonEscaping safe nullable =>
    cases single <;> cases compare <;> cases known <;> cases receiverShape <;>
      cases nonEscaping <;> simp [eligible, receiverEligible] at shape ⊢

theorem clean_direct_name_receiver_is_eligible (safeCall receiverNullable : Bool) :
    eligible {
      singleArgument := true
      compareToName := true
      knownComparableCallee := true
      receiverShape := .directName
      receiverNonEscaping := true
      safeCall := safeCall
      receiverNullable := receiverNullable
    } = true := rfl

theorem clean_null_asserted_name_receiver_is_eligible (safeCall receiverNullable : Bool) :
    eligible {
      singleArgument := true
      compareToName := true
      knownComparableCallee := true
      receiverShape := .nullAssertedName
      receiverNonEscaping := true
      safeCall := safeCall
      receiverNullable := receiverNullable
    } = true := rfl

theorem escaped_receiver_is_not_eligible (shape : ReceiverShape)
    (safeCall receiverNullable : Bool) :
    eligible {
      singleArgument := true
      compareToName := true
      knownComparableCallee := true
      receiverShape := shape
      receiverNonEscaping := false
      safeCall := safeCall
      receiverNullable := receiverNullable
    } = false := by
  cases shape <;> rfl

theorem call_shape_does_not_change_eligibility (facts : Facts) :
    eligible { facts with safeCall := true } =
      eligible { facts with safeCall := false } := rfl

theorem receiver_nullability_does_not_change_eligibility (facts : Facts) :
    eligible { facts with receiverNullable := true } =
      eligible { facts with receiverNullable := false } := rfl

end ParserProofs.ComparableCharCompareTo
