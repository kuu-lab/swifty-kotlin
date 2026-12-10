set_option warningAsError true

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
