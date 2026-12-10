import Init.Data.List.Sort

set_option warningAsError true

namespace ParserProofs.SyntheticCompanionInitialization

inductive OwnerKind where
  | ineligible
  | classNominal
  | interface
  | enumClass
  deriving BEq, DecidableEq, Repr, Inhabited

structure Candidate where
  symbol : Nat
  isObject : Bool
  isSynthetic : Bool
  isExpect : Bool
  isExternal : Bool
  ownerKind : OwnerKind
  ownerCompanionMatches : Bool
  orderingKey : List Nat
  deriving BEq, DecidableEq, Repr, Inhabited

structure PlanEntry where
  symbol : Nat
  emitNominal : Bool
  deriving BEq, DecidableEq, Repr, Inhabited

/-- The semantic gate copied from KIR lowering: only an internally synthesized,
    non-expect companion object owned by a class, interface or enum class is
    materialized, and the owner must still regard this object as its companion. -/
def eligible (candidate : Candidate) : Bool :=
  candidate.isObject &&
    candidate.isSynthetic &&
    !candidate.isExpect &&
    !candidate.isExternal &&
    candidate.ownerCompanionMatches &&
    (candidate.ownerKind == .classNominal ||
      candidate.ownerKind == .interface ||
      candidate.ownerKind == .enumClass)

/-- UTF-8/Unicode-scalar lexicographic order transported as one scalar per word. -/
def scalarLexLess : List Nat → List Nat → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | leftHead :: leftTail, rightHead :: rightTail =>
    if leftHead < rightHead then
      true
    else if leftHead == rightHead then
      scalarLexLess leftTail rightTail
    else
      false

/-- Names are the primary ordering key. Symbol IDs only order the otherwise
    impossible same-name tie so malformed input still has one deterministic plan. -/
def precedes (left right : Candidate) : Bool :=
  if left.orderingKey == right.orderingKey then
    left.symbol < right.symbol
  else
    scalarLexLess left.orderingKey right.orderingKey

def uniqueBySymbol (candidates : List Candidate) : List Candidate :=
  (candidates.foldl (fun selected candidate =>
    if selected.any fun existing => existing.symbol == candidate.symbol then
      selected
    else
      candidate :: selected) []).reverse

/-- Reflexive form of `precedes` for the merge sort. Duplicate symbols are
    removed before sorting, so the equal-key symbol tie is total there. -/
def precedesOrEqual (left right : Candidate) : Bool :=
  if left.orderingKey == right.orderingKey then
    left.symbol <= right.symbol
  else
    scalarLexLess left.orderingKey right.orderingKey

def sortByOrderingKey (candidates : List Candidate) : List Candidate :=
  candidates.mergeSort precedesOrEqual

/-- Compute the emission order first and suppress existing globals afterwards.
    `emitNominal` is independent: it is true exactly when no nominal type for
    the companion already exists in the KIR arena. -/
def synthesisPlan (references : List Candidate) (existingGlobals existingNominals : List Nat) :
    List PlanEntry :=
  let ordered := sortByOrderingKey (uniqueBySymbol (references.filter eligible))
  ordered.filterMap fun candidate =>
    if existingGlobals.contains candidate.symbol then
      none
    else
      some ⟨candidate.symbol, !existingNominals.contains candidate.symbol⟩

def encodePlan (entries : List PlanEntry) : List UInt64 :=
  entries.flatMap fun entry =>
    [UInt64.ofNat entry.symbol, if entry.emitNominal then 1 else 0]

private def candidateOf (symbol : Nat) (orderingKey : List Nat) : Candidate :=
  ⟨symbol, true, true, false, false, .classNominal, true, orderingKey⟩

private def keyOf (text : String) : List Nat :=
  text.toList.map Char.toNat

theorem unreferenced_companion_is_not_synthesized :
    synthesisPlan [] [] [] = [] := by
  native_decide

theorem duplicate_references_are_synthesized_once :
    synthesisPlan [candidateOf 7 (keyOf "pkg.Owner.Companion"), candidateOf 7 (keyOf "pkg.Owner.Companion")] [] [] =
      [⟨7, true⟩] := by
  native_decide

theorem fq_name_order_controls_generation_order :
    synthesisPlan [candidateOf 9 (keyOf "z.Owner.Companion"), candidateOf 4 (keyOf "a.Owner.Companion")] [] [] =
      [⟨4, true⟩, ⟨9, true⟩] := by
  native_decide

theorem equal_fq_names_use_symbol_order_as_deterministic_tie_break :
    synthesisPlan [candidateOf 9 (keyOf "a.Owner.Companion"), candidateOf 4 (keyOf "a.Owner.Companion")] [] [] =
      [⟨4, true⟩, ⟨9, true⟩] := by
  native_decide

theorem expect_companion_is_not_synthesized :
    synthesisPlan [⟨7, true, true, true, false, .classNominal, true, keyOf "a.Owner.Companion"⟩] [] [] = [] := by
  native_decide

theorem external_companion_is_not_synthesized :
    synthesisPlan [⟨7, true, true, false, true, .classNominal, true, keyOf "a.Owner.Companion"⟩] [] [] = [] := by
  native_decide

theorem non_object_is_not_synthesized :
    synthesisPlan [⟨7, false, true, false, false, .classNominal, true, keyOf "a.Owner.Companion"⟩] [] [] = [] := by
  native_decide

theorem mismatched_owner_companion_is_not_synthesized :
    synthesisPlan [⟨7, true, true, false, false, .classNominal, false, keyOf "a.Owner.Companion"⟩] [] [] = [] := by
  native_decide

theorem package_owned_object_is_not_synthesized :
    synthesisPlan [⟨7, true, true, false, false, .ineligible, true, keyOf "a.Owner.Companion"⟩] [] [] = [] := by
  native_decide

theorem interface_and_enum_owners_are_eligible :
    synthesisPlan
      [⟨7, true, true, false, false, .interface, true, keyOf "a.Interface.Companion"⟩,
       ⟨8, true, true, false, false, .enumClass, true, keyOf "z.Enum.Companion"⟩] [] [] =
      [⟨7, true⟩, ⟨8, true⟩] := by
  native_decide

theorem existing_global_suppresses_all_declarations_for_that_companion :
    synthesisPlan [candidateOf 7 (keyOf "a.Owner.Companion")] [7] [] = [] := by
  native_decide

theorem existing_nominal_is_reused_while_global_and_initializer_are_emitted :
    synthesisPlan [candidateOf 7 (keyOf "a.Owner.Companion")] [] [7] = [⟨7, false⟩] := by
  native_decide

theorem eligibility_gate_matches_reference_shape (candidate : Candidate)
    (h : eligible candidate = true) :
    candidate.isObject = true ∧ candidate.isSynthetic = true ∧
      candidate.isExpect = false ∧ candidate.isExternal = false ∧
      candidate.ownerCompanionMatches = true := by
  cases candidate
  rename_i symbol isObject isSynthetic isExpect isExternal ownerKind ownerCompanionMatches orderingKey
  cases isObject <;> cases isSynthetic <;> cases isExpect <;> cases isExternal <;> cases ownerCompanionMatches <;>
    simp [eligible] at h ⊢

end ParserProofs.SyntheticCompanionInitialization
