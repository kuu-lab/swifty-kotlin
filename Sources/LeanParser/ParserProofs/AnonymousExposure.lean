set_option warningAsError true

namespace ParserProofs.AnonymousExposure

/-- The source language's three nullability states. `platformType` is kept
    distinct here because supertype exposure preserves it, while the `Any`
    fallback widens it to nullable just like the Swift implementation did. -/
inductive Nullability where
  | nonNull
  | nullable
  | platformType
  deriving DecidableEq, Repr

/-- One direct supertype row. Swift serializes only the semantic fact needed
    by the policy: whether this row is `kotlin.Any`. -/
structure Supertype where
  isAny : Bool
  deriving DecidableEq, Repr

/-- Raw facts for one type node. The root flag makes the owner's visibility
    meaningful; recursive nodes always pass `isRoot = false`. -/
structure Query where
  ownerIsPrivate : Bool
  isRoot : Bool
  nodeIsClass : Bool
  symbolIsClass : Bool
  symbolIsSynthetic : Bool
  symbolIsObjectLiteralSynthetic : Bool
  supertypes : List Supertype
  nullability : Nullability
  deriving DecidableEq

/-- The exposure decision for a node. `descend` is used only for a non-class
    root, where Swift owns traversal into function type structure. -/
inductive Decision where
  | keepPrivate
  | descend
  | keepNominal
  | exposeSupertype (index : Nat)
  | exposeAny
  | rejectMultipleSupertypes
  deriving DecidableEq, Repr

/-- Object-literal exposure applies only when all three synthetic identity
    facts hold. Keeping them separate in the input prevents Swift from
    collapsing distinct symbol-table facts into one opaque boolean. -/
def isSyntheticObjectLiteral (query : Query) : Bool :=
  query.symbolIsClass && query.symbolIsSynthetic && query.symbolIsObjectLiteralSynthetic

/-- Indices of non-`Any` supertypes in their original declaration order. -/
def nonAnySupertypeIndices (supertypes : List Supertype) : List Nat :=
  supertypes.zipIdx.filterMap fun (supertype, index) =>
    if supertype.isAny then none else some index

/-- The policy formerly implemented by `exposedAnonymousType` in Swift.
    Priority is deliberate: a private root wins before all structural exposure,
    non-class roots descend before object identity is considered, non-object
    nominals never inspect their supertype count, and multiple non-`Any`
    supertypes reject before zero or one can select a fallback. -/
def decide (query : Query) : Decision :=
  if query.isRoot && query.ownerIsPrivate then
    .keepPrivate
  else if !query.nodeIsClass then
    .descend
  else if !isSyntheticObjectLiteral query then
    .keepNominal
  else
    match nonAnySupertypeIndices query.supertypes with
    | [] => .exposeAny
    | [index] => .exposeSupertype index
    | _ => .rejectMultipleSupertypes

/-- Nullability carried by the replacement type. A selected supertype keeps
    the object's exact nullability, including platform nullability. The `Any`
    fallback has only the two canonical forms, so nullable and platform input
    both become nullable `Any`. -/
def replacementNullability (query : Query) : Nullability :=
  match decide query with
  | .exposeAny =>
    match query.nullability with
    | .nonNull => .nonNull
    | .nullable | .platformType => .nullable
  | _ => query.nullability

def anySupertype : Supertype := ⟨true⟩
def plainSupertype : Supertype := ⟨false⟩

def objectQuery (supertypes : List Supertype) (nullability : Nullability) : Query :=
  ⟨false, false, true, true, true, true, supertypes, nullability⟩

theorem private_root_precedes_every_node_policy
    (nodeIsClass symbolIsClass symbolIsSynthetic symbolIsObjectLiteral : Bool)
    (supertypes : List Supertype) (nullability : Nullability) :
    decide ⟨true, true, nodeIsClass, symbolIsClass, symbolIsSynthetic,
      symbolIsObjectLiteral, supertypes, nullability⟩ = .keepPrivate := by
  simp [decide]

theorem private_fact_is_root_only_instance :
    decide ⟨true, false, false, false, false, false, [], .nonNull⟩ = .descend := by
  native_decide

theorem private_root_beats_multiple_supertypes_instance :
    decide ⟨true, true, true, true, true, true,
      [plainSupertype, plainSupertype], .nonNull⟩ = .keepPrivate := by
  native_decide

theorem non_class_root_descends_before_object_identity_instance :
    decide ⟨false, true, false, true, true, true,
      [plainSupertype, plainSupertype], .nonNull⟩ = .descend := by
  native_decide

theorem object_literal_identification_requires_all_three_facts_instance :
    decide ⟨false, false, true, false, true, true,
      [plainSupertype, plainSupertype], .nonNull⟩ = .keepNominal ∧
    decide ⟨false, false, true, true, false, true,
      [plainSupertype, plainSupertype], .nonNull⟩ = .keepNominal ∧
    decide ⟨false, false, true, true, true, false,
      [plainSupertype, plainSupertype], .nonNull⟩ = .keepNominal := by
  native_decide

theorem any_rows_are_ignored_and_original_index_is_kept_instance :
    decide (objectQuery [anySupertype, plainSupertype] .nonNull) = .exposeSupertype 1 := by
  native_decide

theorem zero_non_any_supertypes_expose_any_instance :
    decide (objectQuery [anySupertype, anySupertype] .nonNull) = .exposeAny ∧
    decide (objectQuery [] .nonNull) = .exposeAny := by
  native_decide

theorem multiple_non_any_supertypes_reject_instance :
    decide (objectQuery [plainSupertype, anySupertype, plainSupertype] .nonNull) =
      .rejectMultipleSupertypes := by
  native_decide

theorem selected_supertype_preserves_exact_nullability_instance :
    replacementNullability (objectQuery [plainSupertype] .nullable) = .nullable ∧
    replacementNullability (objectQuery [plainSupertype] .platformType) = .platformType := by
  native_decide

theorem any_fallback_nullability_matches_legacy_widening_instance :
    replacementNullability (objectQuery [anySupertype] .nonNull) = .nonNull ∧
    replacementNullability (objectQuery [anySupertype] .nullable) = .nullable ∧
    replacementNullability (objectQuery [anySupertype] .platformType) = .nullable := by
  native_decide

end ParserProofs.AnonymousExposure
