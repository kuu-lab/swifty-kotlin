
section

/- Original module: AnonymousExposure. -/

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

private theorem filterMap_zipIdx_all_any
    (supertypes : List Supertype) (start : Nat)
    (hAllAny : ∀ s ∈ supertypes, s.isAny = true) :
    (supertypes.zipIdx start).filterMap (fun (supertype, index) =>
      if supertype.isAny then none else some index) = [] := by
  induction supertypes generalizing start with
  | nil => rfl
  | cons s rest ih =>
    have hs : s.isAny = true := hAllAny s (by simp)
    have hRest : ∀ x ∈ rest, x.isAny = true := fun x hx => hAllAny x (by simp [hx])
    simp [List.zipIdx_cons, hs, ih (start + 1) hRest]

private theorem nonAnySupertypeIndices_all_any
    (supertypes : List Supertype) (hAllAny : ∀ s ∈ supertypes, s.isAny = true) :
    nonAnySupertypeIndices supertypes = [] := by
  exact filterMap_zipIdx_all_any supertypes 0 hAllAny

private theorem nonAnySupertypeIndices_single_non_any
    (prefixAny suffixAny : List Supertype)
    (hPrefix : ∀ s ∈ prefixAny, s.isAny = true)
    (hSuffix : ∀ s ∈ suffixAny, s.isAny = true) :
    nonAnySupertypeIndices (prefixAny ++ [plainSupertype] ++ suffixAny) = [prefixAny.length] := by
  unfold nonAnySupertypeIndices
  rw [List.append_assoc, List.zipIdx_append, List.filterMap_append]
  rw [filterMap_zipIdx_all_any prefixAny 0 hPrefix]
  simp only [plainSupertype, List.cons_append, List.nil_append, Nat.zero_add, List.zipIdx_cons,
    Bool.false_eq_true, ↓reduceIte, Option.some.injEq, List.filterMap_cons_some,
    filterMap_zipIdx_all_any suffixAny (prefixAny.length + 1) hSuffix]

theorem private_fact_is_root_only
    (ownerIsPrivate symbolIsClass symbolIsSynthetic symbolIsObjectLiteral : Bool)
    (supertypes : List Supertype) (nullability : Nullability) :
    decide ⟨ownerIsPrivate, false, false, symbolIsClass, symbolIsSynthetic,
      symbolIsObjectLiteral, supertypes, nullability⟩ = .descend := by
  simp [decide]

theorem private_root_beats_multiple_supertypes
    (supertypes : List Supertype) (nullability : Nullability) :
    decide ⟨true, true, true, true, true, true, supertypes, nullability⟩ = .keepPrivate := by
  simp [decide]

theorem non_class_root_descends_before_object_identity
    (isRoot symbolIsClass symbolIsSynthetic symbolIsObjectLiteral : Bool)
    (supertypes : List Supertype) (nullability : Nullability) :
    decide ⟨false, isRoot, false, symbolIsClass, symbolIsSynthetic,
      symbolIsObjectLiteral, supertypes, nullability⟩ = .descend := by
  simp [decide]

theorem object_literal_identification_requires_all_three_facts
    (query : Query)
    (hNotPrivateRoot : (query.isRoot && query.ownerIsPrivate) = false)
    (hClass : query.nodeIsClass = true)
    (hMissingFact :
      query.symbolIsClass = false ∨
      query.symbolIsSynthetic = false ∨
      query.symbolIsObjectLiteralSynthetic = false) :
    decide query = .keepNominal := by
  rcases hMissingFact with h | h | h <;>
    simp [decide, isSyntheticObjectLiteral, hNotPrivateRoot, hClass, h]

theorem any_rows_are_ignored_and_original_index_is_kept
    (prefixAny suffixAny : List Supertype) (nullability : Nullability)
    (hPrefix : ∀ s ∈ prefixAny, s.isAny = true)
    (hSuffix : ∀ s ∈ suffixAny, s.isAny = true) :
    decide (objectQuery (prefixAny ++ [plainSupertype] ++ suffixAny) nullability) =
      .exposeSupertype prefixAny.length := by
  unfold decide objectQuery isSyntheticObjectLiteral
  simp only [Bool.and_false, Bool.false_eq_true, ↓reduceIte, Bool.not_true, Bool.and_true]
  rw [nonAnySupertypeIndices_single_non_any prefixAny suffixAny hPrefix hSuffix]

theorem zero_non_any_supertypes_expose_any
    (supertypes : List Supertype) (nullability : Nullability)
    (hAllAny : ∀ s ∈ supertypes, s.isAny = true) :
    decide (objectQuery supertypes nullability) = .exposeAny := by
  simp [decide, objectQuery, isSyntheticObjectLiteral,
    nonAnySupertypeIndices_all_any supertypes hAllAny]

theorem multiple_non_any_supertypes_reject
    (supertypes : List Supertype) (nullability : Nullability)
    (hMany : 2 ≤ (nonAnySupertypeIndices supertypes).length) :
    decide (objectQuery supertypes nullability) = .rejectMultipleSupertypes := by
  unfold decide
  simp only [objectQuery, isSyntheticObjectLiteral, Bool.and_false, Bool.false_eq_true, ↓reduceIte,
    Bool.not_true, Bool.and_true]
  cases hIdx : nonAnySupertypeIndices supertypes with
  | nil =>
    rw [hIdx] at hMany
    simp only [List.length_nil, Nat.le_zero_eq, reduceCtorEq] at hMany
  | cons a rest =>
    cases rest with
    | nil =>
      rw [hIdx] at hMany
      simp only [List.length_cons, List.length_nil, Nat.zero_add, Nat.reduceLeDiff] at hMany
    | cons b tail =>
      rfl

theorem selected_supertype_preserves_exact_nullability
    (query : Query) (index : Nat)
    (hExpose : decide query = .exposeSupertype index) :
    replacementNullability query = query.nullability := by
  simp [replacementNullability, hExpose]

theorem any_fallback_nullability_matches_legacy_widening
    (query : Query)
    (hExpose : decide query = .exposeAny) :
    replacementNullability query =
      match query.nullability with
      | .nonNull => .nonNull
      | .nullable | .platformType => .nullable := by
  simp [replacementNullability, hExpose]

end ParserProofs.AnonymousExposure

end

section

/- Original module: InferredPropertyPrecheckToPublication. -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.InferredPropertyPrecheck

inductive GetterShape where
  | absent
  | expression
  | other
  deriving DecidableEq

inductive SetterShape where
  | absent
  | unit
  | body
  deriving DecidableEq

inductive Probe where
  | skip
  | getter
  | extensionGetter
  | initializer
  | lazyBody
  deriving DecidableEq

structure Shape where
  hasDeclaredType : Bool
  hasBackingField : Bool
  hasReceiver : Bool
  hasResolvedReceiver : Bool
  isVar : Bool
  hasTypeParameters : Bool
  hasContextReceivers : Bool
  getter : GetterShape
  getterHasReturnType : Bool
  setter : SetterShape
  hasInitializer : Bool
  hasDelegate : Bool
  isLazyDelegate : Bool
  hasDelegateParameters : Bool
  hasDelegateExpressionBody : Bool

def canProbeGetter (s : Shape) : Bool :=
  s.getter == .expression && !s.getterHasReturnType && s.setter == .absent && !s.isVar &&
    !s.hasTypeParameters && !s.hasContextReceivers && !s.hasInitializer && !s.hasDelegate

def select (s : Shape) : Probe :=
  if s.hasDeclaredType || s.hasBackingField then
    .skip
  else if s.hasResolvedReceiver then
    if s.hasReceiver && canProbeGetter s then .extensionGetter else .skip
  else if s.hasReceiver then
    .skip
  else if s.getter != .absent then
    if canProbeGetter s then .getter else .skip
  else if s.setter == .body then
    .skip
  else if !s.hasDelegate && s.hasInitializer then
    .initializer
  else if s.hasDelegate && !s.hasInitializer && !s.isVar && !s.hasDelegateParameters &&
      s.isLazyDelegate && s.hasDelegateExpressionBody then
    .lazyBody
  else
    .skip

theorem declaredTypeOrBackingFieldSkips (s : Shape)
    (h : s.hasDeclaredType = true ∨ s.hasBackingField = true) :
    select s = .skip := by
  rcases h with h | h <;> simp [select, h]

theorem unresolvedExtensionSkips (s : Shape)
    (receiver : s.hasReceiver = true) (unresolved : s.hasResolvedReceiver = false) :
    select s = .skip := by
  simp [select, receiver, unresolved]

private theorem iteProbeEq {p : Prop} [Decidable p] (yes no expected : Probe) :
    (if p then yes else no) = expected ↔
      (p ∧ yes = expected) ∨ (¬p ∧ no = expected) := by
  by_cases h : p <;> simp [h]

theorem extensionGetterRequiresResolvedReceiver (s : Shape)
    (h : select s = .extensionGetter) :
    s.hasReceiver = true ∧ s.hasResolvedReceiver = true := by
  simp [select, iteProbeEq, and_assoc] at h
  obtain ⟨_, _, resolved, receiver, _⟩ := h
  exact ⟨receiver, resolved⟩

theorem lazyBodyRequiresLazyDelegate (s : Shape)
    (h : select s = .lazyBody) :
    s.hasDelegate = true ∧ s.isLazyDelegate = true ∧ s.hasDelegateExpressionBody = true := by
  simp [select, iteProbeEq, and_assoc] at h
  obtain ⟨_, _, _, _, _, _, _, hasDelegate, _, _, _, lazyDelegate, body⟩ := h
  exact ⟨hasDelegate, lazyDelegate, body⟩

end ParserProofs.InferredPropertyPrecheck
end

section
namespace ParserProofs.InferredPropertyPublication

inductive AccessorBody where
  | absentOrUnit
  | block
  | expression
  deriving DecidableEq

inductive Publication where
  | ineligible
  | getter
  | initializer
  deriving DecidableEq

structure Shape where
  hasDeclaredType : Bool
  hasBackingField : Bool
  hasReceiver : Bool
  hasDelegate : Bool
  hasInitializer : Bool
  isVar : Bool
  hasContextReceivers : Bool
  hasTypeParameters : Bool
  getterHasReturnType : Bool
  getterBody : AccessorBody
  hasSetter : Bool
  setterHasBody : Bool

def select (s : Shape) : Publication :=
  if s.hasDeclaredType || s.hasBackingField || s.hasReceiver || s.hasDelegate then
    .ineligible
  else if s.hasInitializer then
    if s.getterBody != .absentOrUnit || s.setterHasBody then .initializer else .ineligible
  else if !s.isVar && !s.hasContextReceivers && !s.hasTypeParameters && !s.hasSetter &&
      !s.getterHasReturnType && s.getterBody == .expression then
    .getter
  else
    .ineligible

theorem getter_iff (s : Shape) :
    select s = .getter ↔
      s.hasDeclaredType = false ∧ s.hasBackingField = false ∧ s.hasReceiver = false ∧
      s.hasDelegate = false ∧ s.hasInitializer = false ∧ s.isVar = false ∧
      s.hasContextReceivers = false ∧ s.hasTypeParameters = false ∧ s.hasSetter = false ∧
      s.getterHasReturnType = false ∧ s.getterBody = .expression := by
  simp only [select]
  (repeat' split) <;> simp_all [and_assoc]
  intros
  simp_all

theorem initializer_iff (s : Shape) :
    select s = .initializer ↔
      s.hasDeclaredType = false ∧ s.hasBackingField = false ∧ s.hasReceiver = false ∧
      s.hasDelegate = false ∧ s.hasInitializer = true ∧
      (s.getterBody ≠ .absentOrUnit ∨ s.setterHasBody = true) := by
  simp only [select]
  (repeat' split) <;> simp_all [and_assoc]
  intros
  simp_all

end ParserProofs.InferredPropertyPublication
end

end
