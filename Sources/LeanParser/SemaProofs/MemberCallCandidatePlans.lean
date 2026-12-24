import Init.Data.List.Lemmas
import Std.Data.HashMap
import Std.Data.HashSet
import Std.Data.HashSet.Lemmas
import ParserProofs.GeneratedEnumCodes

section

section

/- Original module: MemberCallBinding. -/

set_option warningAsError true

namespace ParserProofs.MemberCallBinding

structure Candidate where
  symbol : UInt64
  owner : Option UInt64
  imported : Bool
  isExtension : Bool := false
  extensionArityMatches : Bool := false
  extensionSubtypeMatches : Bool := false
  extensionNominalMatches : Bool := false
  deriving DecidableEq, Repr

def bfsOwners (directSupertypes : UInt64 → List UInt64) (root : UInt64) (ownerLimit : Nat) : List UInt64 := Id.run do
  let mut queue := #[root]
  let mut cursor := 0
  let mut visitedReversed : List UInt64 := []
  let mut visited : Std.HashSet UInt64 := {}
  let mut pendingCounts : Std.HashMap UInt64 Nat := {(root, 1)}
  for _ in [0:ownerLimit] do
    if cursor >= queue.size then break
    let owner := queue[cursor]!
    cursor := cursor + 1
    pendingCounts := pendingCounts.insert owner ((pendingCounts.getD owner 0) - 1)
    if !visited.contains owner then
      visited := visited.insert owner
      visitedReversed := owner :: visitedReversed
      let next := (directSupertypes owner).filter fun supertype =>
        !visited.contains supertype && pendingCounts.getD supertype 0 == 0
      for supertype in next do
        queue := queue.push supertype
        pendingCounts := pendingCounts.insert supertype ((pendingCounts.getD supertype 0) + 1)
  return visitedReversed.reverse

def candidateBefore (left right : Candidate) : Bool :=
  if left.imported == right.imported then left.symbol ≤ right.symbol else left.imported

def extensionReceiverMatches
    (nameIsNullOrEmpty : Bool) (argumentCount : Nat) (candidate : Candidate) : Bool :=
  candidate.extensionArityMatches &&
    (candidate.extensionSubtypeMatches ||
      (argumentCount == 0 && nameIsNullOrEmpty && candidate.extensionNominalMatches))

def availableCandidates
    (owners : List UInt64) (nullableReceiver nameIsNullOrEmpty : Bool) (argumentCount : Nat)
    (candidates : List Candidate) : List Candidate :=
  let ownerSet := Std.HashSet.ofList owners
  (candidates.filter fun candidate =>
    if candidate.isExtension then
      nullableReceiver && extensionReceiverMatches nameIsNullOrEmpty argumentCount candidate
    else
      match candidate.owner with
      | some owner => ownerSet.contains owner
      | none => false).mergeSort candidateBefore

def selectFirstCompatible
    (candidates : List Candidate) (compatible : UInt64 → Bool) : Option Candidate :=
  candidates.find? fun candidate => compatible candidate.symbol

end ParserProofs.MemberCallBinding

end

section

/- Original module: RegularMemberCandidatePlan. -/

set_option warningAsError true

namespace ParserProofs.RegularMemberCandidatePlan

inductive Adjustment where
  | unchanged
  | withDefault
  | coerceIn
  deriving DecidableEq, Repr

structure CandidateFacts where
  isFunction : Bool
  isSourceBacked : Bool
  hasMutableMapReceiver : Bool
  hasFloatingRangeParameter : Bool
  deriving DecidableEq, Repr

structure Input where
  adjustment : Adjustment
  receiverIsMutableMap : Bool
  floatingPointRangeArguments : List Bool
  candidates : List Nat
  genericRangeCandidates : List Nat
  candidateFacts : List CandidateFacts
  deriving DecidableEq, Repr

def emptyFacts : CandidateFacts :=
  { isFunction := false
    isSourceBacked := false
    hasMutableMapReceiver := false
    hasFloatingRangeParameter := false }

def factsFor (input : Input) (candidate : Nat) : CandidateFacts :=
  input.candidateFacts.getD candidate emptyFacts

def isMutableMapCandidate (input : Input) (candidate : Nat) : Bool :=
  let facts := factsFor input candidate
  facts.isSourceBacked && facts.hasMutableMapReceiver

def isFloatingRangeCandidate (input : Input) (candidate : Nat) : Bool :=
  (factsFor input candidate).hasFloatingRangeParameter

def isAppendableFloatingRangeCandidate (input : Input) (candidate : Nat) : Bool :=
  let facts := factsFor input candidate
  facts.isFunction && facts.isSourceBacked && facts.hasFloatingRangeParameter

def plan (input : Input) : List Nat :=
  match input.adjustment with
  | .unchanged => input.candidates
  | .withDefault =>
    let mutableMapCandidates := input.candidates.filter (isMutableMapCandidate input)
    if input.receiverIsMutableMap && !mutableMapCandidates.isEmpty then mutableMapCandidates
    else input.candidates
  | .coerceIn =>
    if input.floatingPointRangeArguments.any id then
      let additions := input.genericRangeCandidates.filter fun candidate =>
        isAppendableFloatingRangeCandidate input candidate
          && !(input.candidates.contains candidate)
      input.candidates ++ additions
    else
      input.candidates.filter fun candidate => !isFloatingRangeCandidate input candidate

private def planFast (input : Input) : List Nat :=
  match input.adjustment with
  | .unchanged => input.candidates
  | .withDefault =>
    let mutableMapCandidates := input.candidates.filter (isMutableMapCandidate input)
    if input.receiverIsMutableMap && !mutableMapCandidates.isEmpty then mutableMapCandidates
    else input.candidates
  | .coerceIn =>
    if input.floatingPointRangeArguments.any id then
      let seen := Std.HashSet.ofList input.candidates
      let additions := input.genericRangeCandidates.filter fun candidate =>
        isAppendableFloatingRangeCandidate input candidate
          && !(seen.contains candidate)
      input.candidates ++ additions
    else
      input.candidates.filter fun candidate => !isFloatingRangeCandidate input candidate

@[csimp] private theorem plan_eq_fast : @plan = @planFast := by
  funext input
  unfold plan planFast
  cases input.adjustment with
  | unchanged => rfl
  | withDefault => rfl
  | coerceIn =>
    by_cases h : input.floatingPointRangeArguments.any id = true
    · simp only [h, ↓reduceIte]
      have hfilter :
          input.genericRangeCandidates.filter (fun candidate =>
            isAppendableFloatingRangeCandidate input candidate
              && !input.candidates.contains candidate) =
          input.genericRangeCandidates.filter (fun candidate =>
            isAppendableFloatingRangeCandidate input candidate
              && !(Std.HashSet.ofList input.candidates).contains candidate) := by
        apply List.filter_congr
        intro candidate _
        simp
      rw [hfilter]
    · simp only [h, Bool.false_eq_true, ↓reduceIte]

def readNat (words : Array UInt64) (index : Nat) : Nat :=
  ((words[index]?).getD 0).toNat

def readNatList (words : Array UInt64) (start count : Nat) : List Nat :=
  (List.range count).map fun offset => readNat words (start + offset)

def readBoolList (words : Array UInt64) (start count : Nat) : List Bool :=
  (List.range count).map fun offset => readNat words (start + offset) == 1

def readFacts (words : Array UInt64) (start count : Nat) : List CandidateFacts :=
  (List.range count).map fun offset =>
    let row := start + offset * 4
    { isFunction := readNat words row == 1
      isSourceBacked := readNat words (row + 1) == 1
      hasMutableMapReceiver := readNat words (row + 2) == 1
      hasFloatingRangeParameter := readNat words (row + 3) == 1 }

def decodeInput (words : Array UInt64) : Option Input := do
  if words.size < 6 then none else
  let adjustment ←
    match readNat words 0 with
    | 0 => some Adjustment.withDefault
    | 1 => some Adjustment.coerceIn
    | 2 => some Adjustment.unchanged
    | _ => none
  let receiverIsMutableMapWord := readNat words 1
  let argumentCount := readNat words 2
  let candidateCount := readNat words 3
  let genericCandidateCount := readNat words 4
  let factsCount := readNat words 5
  let expectedCount := 6 + argumentCount + candidateCount + genericCandidateCount + factsCount * 4
  if words.size != expectedCount || receiverIsMutableMapWord > 1 then none else
  let argumentStart := 6
  let candidateStart := argumentStart + argumentCount
  let genericCandidateStart := candidateStart + candidateCount
  let factsStart := genericCandidateStart + genericCandidateCount
  let allBooleanWordsValid :=
    (List.range argumentCount).all fun offset => readNat words (argumentStart + offset) <= 1
      && (List.range (factsCount * 4)).all fun offset => readNat words (factsStart + offset) <= 1
  if !allBooleanWordsValid then none else
  let candidates := readNatList words candidateStart candidateCount
  let genericRangeCandidates := readNatList words genericCandidateStart genericCandidateCount
  if (candidates ++ genericRangeCandidates).any fun candidate => candidate >= factsCount then none else
  some {
    adjustment := adjustment
    receiverIsMutableMap := receiverIsMutableMapWord == 1
    floatingPointRangeArguments := readBoolList words argumentStart argumentCount
    candidates := candidates
    genericRangeCandidates := genericRangeCandidates
    candidateFacts := readFacts words factsStart factsCount
  }

def planWords (words : Array UInt64) : Array UInt64 :=
  match decodeInput words with
  | none => #[]
  | some input => (plan input).toArray.map UInt64.ofNat

end ParserProofs.RegularMemberCandidatePlan

end

end

section

set_option warningAsError true

/-!
# Member-applicability scope tier selection

This module models the production tier-selection rule of
`CallTypeChecker+InapplicableMemberScope.scopeCallCandidatesAfterInapplicableMembers`.
The host still owns type inference, constraint solving, and diagnostic
checkpoint/rollback. Lean owns the deterministic policy around those probes:
which tier is probed, when an inapplicable tier is excluded, when the scope
chain is searched again, and which candidate and known-applicable sets are
returned.

Candidate facts are transport facts computed from the symbol table and type
oracle. Visibility and DSL-marker facts are booleans because those analyses
are context-sensitive host services; the composition of the facts into the
selection rule is fully specified here.
-/

namespace ParserProofs.MemberApplicabilityScope

open ParserProofs.GeneratedEnumCodes

/-- Symbol-kind transport ordinals, matching the Swift `SymbolKind`
declaration order. -/

def kindFunction : Nat := symbolKindFunction
def kindConstructor : Nat := symbolKindConstructor

/-- Applicability of one closed member tier. The probe that establishes this
verdict remains in Swift because it performs type inference and rolls back
probe diagnostics. -/
inductive Applicability where
  | applicable
  | inapplicable
  | deferred
  deriving DecidableEq, Repr

/-- One candidate's facts. `receiverMask` is a little-endian 64-bit bitset:
bit `entry` is set when that implicit-receiver tower entry is a subtype of
the candidate's declared receiver. -/
structure CandidateFacts where
  symbol : Nat
  regularNominal : Bool
  scopeExtension : Bool
  dslBlocked : Bool
  visible : Bool
  admissible : Bool
  receiverMask : List Nat
  deriving DecidableEq, Repr

/-- The action the host must take after a selection step. `probe` means the
host runs the Swift type-inference probe for `probe`; `retryNeeded` means the
host performs another lexical/import scope lookup using the updated
`excluded` set; `final` is the completed selection. -/
inductive PlanAction where
  | final
  | probe
  | retryNeeded
  deriving DecidableEq, Repr

structure SelectionPlan where
  action : PlanAction
  receiver : Nat
  probe : List Nat
  final : List Nat
  excluded : List Nat
  known : List Nat
  deriving DecidableEq, Repr

structure ProbeState where
  original : List Nat
  current : List Nat
  excluded : List Nat
  deriving DecidableEq, Repr

def finalPlan (final excluded known : List Nat) : SelectionPlan :=
  { action := .final, receiver := 0, probe := [], final := final,
    excluded := excluded, known := known }

def probingPlan (probe : List Nat) (receiver : Nat) (excluded : List Nat) : SelectionPlan :=
  { action := .probe, receiver := receiver, probe := probe,
    final := [], excluded := excluded, known := [] }

/-- Insert preserving first-encounter order. The transport treats exclusion
as a set, but keeping order deterministic makes the bridge output stable. -/
def insertUnique (value : Nat) (values : List Nat) : List Nat :=
  if values.contains value then values else values ++ [value]

def unionPreservingOrder (base added : List Nat) : List Nat := Id.run do
  let mut seen := Std.HashSet.ofList base
  let mut additionsRev : List Nat := []
  for value in added do
    if !seen.contains value then
      seen := seen.insert value
      additionsRev := value :: additionsRev
  return base ++ additionsRev.reverse

/-- Read bit `index` from the little-endian 64-bit receiver mask. -/
def receiverMaskBit (words : List Nat) (index : Nat) : Bool :=
  match (words[index / 64]?) with
  | some word => Nat.land word (1 <<< (index % 64)) != 0
  | none => false

def compatibleAt (candidate : CandidateFacts) (index : Nat) : Bool :=
  receiverMaskBit candidate.receiverMask index

def allCompatibleAt (candidates : List CandidateFacts) (index : Nat) : Bool :=
  candidates.all (fun candidate => compatibleAt candidate index)

/-- Pick the first implicit-receiver tower entry that can supply every
candidate's declared receiver. This is the outer-receiver fallback rule:
tower order is significant, so the first common entry wins. -/
def firstCommonReceiver (candidates : List CandidateFacts) (receiverCount : Nat) : Option Nat :=
  (List.range receiverCount).find? (fun index => allCompatibleAt candidates index)

def initialMemberAdmitted (candidate : CandidateFacts) : Bool :=
  candidate.regularNominal && !candidate.dslBlocked && candidate.admissible && candidate.visible

def fallbackMemberVisible (candidate : CandidateFacts) : Bool :=
  !candidate.dslBlocked && candidate.visible

/-- Initial tier selection. A non-empty active-receiver member tier is probed
with receiver entry zero. Only when that tier is absent may the original
scope candidates fall back to an outer receiver; the fallback requires every
original candidate to be a regular nominal member or a scope extension and
requires one common compatible tower receiver before visibility filtering. -/
def seedPlan (receiverCount : Nat) (original initialMembers : List CandidateFacts) : SelectionPlan :=
  let initial := initialMembers.filter initialMemberAdmitted
  if !initial.isEmpty then
    probingPlan (initial.map CandidateFacts.symbol) 0 []
  else
    let canFallBack :=
      !original.isEmpty &&
        original.all (fun candidate => candidate.regularNominal || candidate.scopeExtension)
    if !canFallBack then
      finalPlan (original.map CandidateFacts.symbol) [] []
    else
      match firstCommonReceiver original receiverCount with
      | none => finalPlan (original.map CandidateFacts.symbol) [] []
      | some receiver =>
        let members := original.filter fallbackMemberVisible
        if members.isEmpty then
          finalPlan (original.map CandidateFacts.symbol) [] []
        else
          probingPlan (members.map CandidateFacts.symbol) receiver []

/-- Fold one Swift applicability verdict. Applicable tiers expose exactly the
probed members as known-applicable; deferred tiers keep the same candidate
selection without claiming knowledge; inapplicable tiers join the exclusion
set and request a new lexical/import tier. Before the first exclusion the
public candidate list remains the original scope lookup. -/
def afterProbePlan (verdict : Applicability) (state : ProbeState) : SelectionPlan :=
  let selected := if state.excluded.isEmpty then state.original else state.current
  match verdict with
  | .applicable =>
      finalPlan selected state.excluded state.current
  | .deferred =>
      finalPlan selected state.excluded []
  | .inapplicable =>
      { action := .retryNeeded, receiver := 0, probe := [], final := [],
        excluded := unionPreservingOrder state.excluded state.current, known := [] }

/-- The lookup-time admission rule for a lexical/import retry tier. Symbols
travel as kind ordinals because the scope chain is a host data structure. -/
def retryAdmission (excluded kind dslBlocked accessible : Nat) : Bool :=
  excluded == 0 &&
    (kind == kindFunction || kind == kindConstructor) &&
    dslBlocked == 0 && accessible != 0

/-- Select the retried tier. A tier that is not composed solely of regular
nominal members, has no common compatible receiver, or has no visible
unblocked members is terminal: it is returned as the candidate list without
being probed. Otherwise the visible unblocked members form the next probe
tier at the first common receiver. -/
def retryPlan (receiverCount : Nat) (next : List CandidateFacts) (excluded : List Nat) : SelectionPlan :=
  if next.isEmpty then
    finalPlan [] excluded []
  else if !next.all (fun candidate => candidate.regularNominal) then
    finalPlan (next.map CandidateFacts.symbol) excluded []
  else
    match firstCommonReceiver next receiverCount with
    | none => finalPlan (next.map CandidateFacts.symbol) excluded []
    | some receiver =>
      let visibleNext := next.filter fallbackMemberVisible
      if visibleNext.isEmpty then
        finalPlan (next.map CandidateFacts.symbol) excluded []
      else
        probingPlan (visibleNext.map CandidateFacts.symbol) receiver excluded

theorem applicable_probe_marks_exactly_current_members (state : ProbeState) :
    (afterProbePlan .applicable state).known = state.current := by
  cases state
  simp [afterProbePlan, finalPlan]

theorem deferred_probe_marks_no_known_members (state : ProbeState) :
    (afterProbePlan .deferred state).known = [] := by
  cases state
  simp [afterProbePlan, finalPlan]

theorem unexcluded_applicable_tier_returns_original_scope (original current : List Nat) :
    (afterProbePlan .applicable ⟨original, current, []⟩).final = original := by
  simp [afterProbePlan, finalPlan]

theorem excluded_applicable_tier_returns_current_scope (original current excluded : List Nat)
    (nonempty : excluded ≠ []) :
    (afterProbePlan .applicable ⟨original, current, excluded⟩).final = current := by
  cases excluded with
  | nil => contradiction
  | cons head tail => simp [afterProbePlan, finalPlan]

theorem empty_retry_tier_is_terminal (excluded : List Nat) :
    (retryPlan 4 [] excluded).action = .final ∧
      (retryPlan 4 [] excluded).final = [] := by
  constructor <;> rfl

theorem inapplicable_probe_requires_retry_and_excludes_members_instance :
    let state := ⟨[10], [20, 21], [30]⟩
    (afterProbePlan .inapplicable state).action = .retryNeeded ∧
      (afterProbePlan .inapplicable state).excluded = [30, 20, 21] := by
  simp [afterProbePlan, unionPreservingOrder]

theorem outer_receiver_fallback_prefers_first_common_receiver_instance :
    let nearerOnly := CandidateFacts.mk 40 true false false true true [0b010]
    let outerAlso := CandidateFacts.mk 41 false true false true true [0b110]
    let plan := seedPlan 3 [nearerOnly, outerAlso] []
    plan.action = .probe ∧ plan.receiver = 1 ∧ plan.probe = [40, 41] := by
  decide

theorem retry_admission_composes_all_gates_instance :
    retryAdmission 0 kindFunction 0 1 = true ∧
      retryAdmission 1 kindFunction 0 1 = false ∧
      retryAdmission 0 kindConstructor 1 1 = false ∧
      retryAdmission 0 9 0 1 = false := by
  decide

end ParserProofs.MemberApplicabilityScope

end
