import Std.Data.HashMap
import Std.Data.HashSet
import Std.Data.HashSet.Lemmas

section

/- Original module: ProtectedAccess. -/

set_option warningAsError true

namespace ParserProofs.ProtectedAccess

structure Facts where
  chainOffset : Nat
  chainCount : Nat
  edgeOffset : Nat
  edgeCount : Nat

def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words[index]?.getD 0

def decodeFacts (words : Array UInt64) : Option Facts :=
  if words.size < 2 then none
  else
    let chainCount := (wordAt words 0).toNat
    let edgeCount := (wordAt words 1).toNat
    let edgeOffset := 2 + chainCount
    if words.size != edgeOffset + 2 * edgeCount then none
    else some {
      chainOffset := 2
      chainCount
      edgeOffset
      edgeCount
    }

def edgeParents (words : Array UInt64) (facts : Facts) (child : UInt64) : List UInt64 := Id.run do
  let mut parents : Array UInt64 := #[]
  for index in [0:facts.edgeCount] do
    if wordAt words (facts.edgeOffset + 2 * index) == child then
      parents := parents.push (wordAt words (facts.edgeOffset + 2 * index + 1))
  return parents.toList

private def buildAdjacency (words : Array UInt64) (facts : Facts) :
    Std.HashMap UInt64 (Array UInt64) := Id.run do
  let mut adj : Std.HashMap UInt64 (Array UInt64) := {}
  for index in [0:facts.edgeCount] do
    let child := wordAt words (facts.edgeOffset + 2 * index)
    let parent := wordAt words (facts.edgeOffset + 2 * index + 1)
    adj := adj.alter child fun
      | none => some #[parent]
      | some parents => some (parents.push parent)
  return adj

private def inheritsFromLoop (adj : Std.HashMap UInt64 (Array UInt64))
    (ancestor : UInt64) (queue : Array UInt64) (cursor : Nat) (visited : Std.HashSet UInt64) :
    Nat → Bool
  | 0 => false
  | remaining + 1 =>
    if h : cursor < queue.size then
      let current := queue[cursor]
      if current == ancestor then true
      else
        let (nextQueue, nextVisited) := match adj[current]? with
          | none => (queue, visited)
          | some parents =>
            parents.foldl (fun (q, v) parent =>
              if v.contains parent then (q, v)
              else (q.push parent, v.insert parent)) (queue, visited)
        inheritsFromLoop adj ancestor nextQueue (cursor + 1) nextVisited remaining
    else false

def inheritsFrom (fuel : Nat) (words : Array UInt64) (facts : Facts)
    (ancestor : UInt64) (pending visited : List UInt64) : Bool :=
  match fuel, pending with
  | 0, _ | _, [] => false
  | _, _ =>
    let adj := buildAdjacency words facts
    inheritsFromLoop adj ancestor pending.toArray 0 (Std.HashSet.ofList visited) fuel

def allowsSubclass (ownerIsCompanion jvmStatic : Bool) : Bool :=
  !ownerIsCompanion || jvmStatic

def candidateMatches (candidate scopeOwner : UInt64) (ownerIsCompanion jvmStatic : Bool)
    (words : Array UInt64) (facts : Facts) : Bool :=
  candidate == scopeOwner ||
    (allowsSubclass ownerIsCompanion jvmStatic &&
      inheritsFrom (facts.edgeCount + 2) words facts scopeOwner [candidate] [candidate])

def selectFirstProtectedOwner (candidates : List UInt64) (scopeOwner : UInt64)
    (ownerIsCompanion jvmStatic : Bool) (words : Array UInt64) (facts : Facts) : Option UInt64 :=
  match candidates with
  | [] => none
  | candidate :: rest =>
    if candidateMatches candidate scopeOwner ownerIsCompanion jvmStatic words facts then
      some candidate
    else
      selectFirstProtectedOwner rest scopeOwner ownerIsCompanion jvmStatic words facts

def selectProtectedOwner (words : Array UInt64) (facts : Facts) (scopeOwner : UInt64)
    (ownerIsCompanion jvmStatic : Bool) : Option UInt64 :=
  let candidates := (List.range facts.chainCount).map fun index =>
    wordAt words (facts.chainOffset + index)
  selectFirstProtectedOwner candidates scopeOwner ownerIsCompanion jvmStatic words facts

def receiverAllowed (words : Array UInt64) (facts : Facts) (enclosingClass receiverClass : UInt64) : Bool :=
  receiverClass == enclosingClass ||
    inheritsFrom (facts.edgeCount + 2) words facts enclosingClass [receiverClass] [receiverClass]

def classpathReceiverAllowed (isClasspathStub receiverIsExplicit hasReceiverClass receiverMatches : Bool) : Bool :=
  !(isClasspathStub && receiverIsExplicit) || (hasReceiverClass && receiverMatches)

def protectedAccess (words : Array UInt64) (declaringOwner companionContainer : UInt64)
    (ownerIsCompanion jvmStatic isClasspathStub receiverIsExplicit hasReceiverClass : Bool)
    (enclosingClass receiverClass : UInt64) : Bool :=
  match decodeFacts words with
  | none => false
  | some facts =>
    let scopeOwner := if ownerIsCompanion then companionContainer else declaringOwner
    let ownerSelected := (selectProtectedOwner words facts scopeOwner ownerIsCompanion jvmStatic).isSome
    let receiverMatches := receiverAllowed words facts enclosingClass receiverClass
    ownerSelected && classpathReceiverAllowed isClasspathStub receiverIsExplicit hasReceiverClass receiverMatches

theorem companion_access_requires_lexical_owner (candidate scopeOwner : UInt64)
    (words : Array UInt64) (facts : Facts) :
    candidateMatches candidate scopeOwner true false words facts = (candidate == scopeOwner) := by
  simp [candidateMatches, allowsSubclass]

theorem jvm_static_companion_allows_subclass (candidate scopeOwner : UInt64)
    (words : Array UInt64) (facts : Facts) :
    candidateMatches candidate scopeOwner true true words facts =
      (candidate == scopeOwner || inheritsFrom (facts.edgeCount + 2) words facts scopeOwner [candidate] [candidate]) := by
  simp [candidateMatches, allowsSubclass]

theorem ordinary_protected_access_allows_subclass (candidate scopeOwner : UInt64)
    (words : Array UInt64) (facts : Facts) :
    candidateMatches candidate scopeOwner false false words facts =
      (candidate == scopeOwner || inheritsFrom (facts.edgeCount + 2) words facts scopeOwner [candidate] [candidate]) := by
  simp [candidateMatches, allowsSubclass]

theorem first_matching_parent_is_selected (candidate scopeOwner : UInt64)
    (rest : List UInt64) (words : Array UInt64) (facts : Facts)
    (ownerIsCompanion jvmStatic : Bool)
    (matchProof : candidateMatches candidate scopeOwner ownerIsCompanion jvmStatic words facts = true) :
    selectFirstProtectedOwner (candidate :: rest) scopeOwner ownerIsCompanion jvmStatic words facts =
      some candidate := by
  simp [selectFirstProtectedOwner, matchProof]

theorem explicit_classpath_receiver_is_required (hasReceiverClass receiverMatches : Bool) :
    classpathReceiverAllowed true true hasReceiverClass receiverMatches =
      (hasReceiverClass && receiverMatches) := by
  cases hasReceiverClass <;> cases receiverMatches <;> rfl

theorem source_receiver_is_unconstrained (hasReceiverClass receiverMatches : Bool) :
    classpathReceiverAllowed false true hasReceiverClass receiverMatches = true := by
  cases hasReceiverClass <;> cases receiverMatches <;> rfl

theorem implicit_classpath_receiver_is_unconstrained (hasReceiverClass receiverMatches : Bool) :
    classpathReceiverAllowed true false hasReceiverClass receiverMatches = true := by
  cases hasReceiverClass <;> cases receiverMatches <;> rfl

end ParserProofs.ProtectedAccess

end

section

/- Original module: OuterChainResolution. -/

namespace ParserProofs.OuterChainResolution

inductive ReceiverMatch where
  | unrelated
  | exact
  | subtype
  deriving DecidableEq

structure Capture where
  load : Nat
  kind : ReceiverMatch

structure Node where
  receiverType : Nat
  kind : ReceiverMatch
  directCapture : Option Nat
  outerLink : Option Nat
  receiverCaptures : List Capture

def selectCapture (captures : List Capture) (allowSubtype : Bool) : Option Nat :=
  let first (kind : ReceiverMatch) :=
    captures.findSome? fun capture => if capture.kind = kind then some capture.load else none
  (first .exact).orElse fun () => if allowSubtype then first .subtype else none

def resolve (allowSubtype : Bool) (visited : List Nat) : List Node → Option (List Nat)
  | [] => none
  | node :: rest =>
    if visited.contains node.receiverType then none
    else if node.kind == .exact || (allowSubtype && node.kind == .subtype) then some []
    else if let some load := node.directCapture then some [load]
    else if let some load := node.outerLink then
      (resolve allowSubtype (node.receiverType :: visited) rest).map (load :: ·)
    else (selectCapture node.receiverCaptures allowSubtype).map (· :: [])

private def resolveFastGo (allowSubtype : Bool) (visited : Std.HashSet Nat)
    (acc : List Nat) : List Node → Option (List Nat)
  | [] => none
  | node :: rest =>
    if visited.contains node.receiverType then none
    else if node.kind == .exact || (allowSubtype && node.kind == .subtype) then some acc.reverse
    else if let some load := node.directCapture then some (load :: acc).reverse
    else if let some load := node.outerLink then
      resolveFastGo allowSubtype (visited.insert node.receiverType) (load :: acc) rest
    else (selectCapture node.receiverCaptures allowSubtype).map (fun load => (load :: acc).reverse)

private def resolveFast (allowSubtype : Bool) (visited : List Nat) (nodes : List Node) :
    Option (List Nat) :=
  resolveFastGo allowSubtype (Std.HashSet.ofList visited) [] nodes

private theorem resolveFastGo_eq (allowSubtype : Bool) (visited : List Nat)
    (set : Std.HashSet Nat) (acc : List Nat) (nodes : List Node)
    (hset : ∀ k, set.contains k = visited.contains k) :
    resolveFastGo allowSubtype set acc nodes =
      (resolve allowSubtype visited nodes).map (acc.reverse ++ ·) := by
  induction nodes generalizing visited set acc with
  | nil => simp [resolveFastGo, resolve]
  | cons node rest ih =>
    rw [resolveFastGo, resolve, hset node.receiverType]
    by_cases hvis : visited.contains node.receiverType = true
    · simp [List.contains_iff_mem.mp hvis]
    · simp only [hvis, Bool.false_eq_true, ↓reduceIte]
      by_cases hmatch : (node.kind == .exact || (allowSubtype && node.kind == .subtype)) = true
      · simp [hmatch]
      · simp only [hmatch, Bool.false_eq_true, ↓reduceIte]
        cases hdir : node.directCapture with
        | some load => simp
        | none =>
          cases houter : node.outerLink with
          | some load =>
            dsimp only
            have hset' : ∀ k, (set.insert node.receiverType).contains k =
                (node.receiverType :: visited).contains k := by
              intro k
              by_cases hk : k = node.receiverType <;> simp [hk, Ne.symm, hset k]
            have h := ih (node.receiverType :: visited) (set.insert node.receiverType) (load :: acc) hset'
            rw [h]
            cases resolve allowSubtype (node.receiverType :: visited) rest <;>
              simp [List.append_assoc]
          | none =>
            cases selectCapture node.receiverCaptures allowSubtype <;> simp

@[csimp] private theorem resolve_eq_fast : @resolve = @resolveFast := by
  funext allowSubtype visited nodes
  symm
  have h := resolveFastGo_eq allowSubtype visited (Std.HashSet.ofList visited) [] nodes (by simp)
  simpa [resolveFast] using h

theorem revisit_rejected (allowSubtype : Bool) (node : Node) (rest : List Node)
    (visited : List Nat) :
    resolve allowSubtype (node.receiverType :: visited) (node :: rest) = none := by
  simp [resolve]

theorem exact_capture_preferred (allowSubtype : Bool) (subtypeLoad exactLoad : Nat)
    (rest : List Capture) :
    selectCapture (⟨subtypeLoad, .subtype⟩ :: ⟨exactLoad, .exact⟩ :: rest) allowSubtype =
      some exactLoad := by
  simp [selectCapture, List.findSome?, Option.orElse]

theorem missing_outer_path_has_no_loads (allowSubtype : Bool) (receiver load : Nat)
    (captures : List Capture) :
    resolve allowSubtype [] [⟨receiver, .unrelated, none, some load, captures⟩] = none := by
  cases allowSubtype <;> rfl

end ParserProofs.OuterChainResolution

end

section

/- Original module: StaticMethodTier. -/

set_option warningAsError true

/-!
# Static-method tier selection for class-name receivers

This module models the deterministic part of the class-name receiver path in
`CallTypeChecker+MemberCallInferenceRegularClassNameReceiver.swift`. Swift still
owns symbol-table lookups, lazy imported-metadata materialization, visibility
checking, overload resolution, and diagnostic emission. Lean owns the candidate
predicate, the fully-qualified-to-short-name tier fallback, and the ordering
rule that gives an inaccessible candidate the visibility diagnostic before any
visible overload is resolved.

Symbols and symbol kinds travel as numeric transport facts. Equality of the
owner edge is the only operation performed on symbol words, so the model does
not need source spellings or the compiler's concrete integer representation.
-/

namespace ParserProofs.StaticMethodTier

inductive LookupTier where
  | qualified
  | shortName
  deriving DecidableEq, Repr

/-- Facts needed by the static-member predicate. `parent` is optional because
metadata may not provide an owner edge. `hasSignature` and
`receiverTypeAbsent` are separate facts so the model exactly represents the
production guard rather than inferring one fact from the other. -/
structure CandidateFacts where
  symbolPresent : Bool
  isFunction : Bool
  parent : Option Nat
  hasSignature : Bool
  receiverTypeAbsent : Bool
  deriving DecidableEq, Repr

inductive CandidatePlan where
  | candidates (indices : List Nat)
  | shortNameFallback
  | noCandidates
  deriving DecidableEq, Repr

inductive VisibilityOutcome where
  | elided
  | visible
  | invisible
  deriving DecidableEq, Repr

inductive VisibilityPlan where
  | fallthrough
  | diagnoseInvisible (index : Nat)
  | resolveVisible (indices : List Nat)
  deriving DecidableEq, Repr

/-- A static-method candidate is a present function symbol owned directly by
the receiver nominal, with a known signature and no receiver parameter. The
owner comparison is strict equality: inherited members and same-named members
of other classifiers are outside this pseudo-static tier. -/
def eligibleCandidate (owner : Nat) (candidate : CandidateFacts) : Bool :=
  candidate.symbolPresent &&
    candidate.isFunction &&
    candidate.parent == some owner &&
    candidate.hasSignature &&
    candidate.receiverTypeAbsent

def eligibleCandidateEntries (owner : Nat) (candidates : List CandidateFacts) :
    List (CandidateFacts × Nat) :=
  candidates.zipIdx.filter fun entry => eligibleCandidate owner entry.1

/-- Fully-qualified lookup is authoritative when it yields at least one
eligible static method. Only an empty filtered tier may perform the legacy
short-name lookup; after that lookup there is no further static-method tier. -/
def candidatePlan (tier : LookupTier) (owner : Nat) (candidates : List CandidateFacts) :
    CandidatePlan :=
  let eligible := eligibleCandidateEntries owner candidates
  if eligible.isEmpty then
    match tier with
    | .qualified => .shortNameFallback
    | .shortName => .noCandidates
  else
    .candidates (eligible.map fun entry => entry.2)

def firstInvisibleEntry (outcomes : List VisibilityOutcome) : Option (VisibilityOutcome × Nat) :=
  outcomes.zipIdx.find? fun entry => entry.1 == .invisible

def visibleEntries (outcomes : List VisibilityOutcome) : List (VisibilityOutcome × Nat) :=
  outcomes.zipIdx.filter fun entry => entry.1 == .visible

/-- Inaccessible candidates are diagnosed before overload resolution, even if
the same tier also contains visible candidates. Hidden-compatibility symbols
that the host visibility partition elided entirely do not produce either arm;
when nothing visible remains, the caller falls through to the next receiver
interpretation. -/
def visibilityPlan (outcomes : List VisibilityOutcome) : VisibilityPlan :=
  match firstInvisibleEntry outcomes with
  | some entry => .diagnoseInvisible entry.2
  | none =>
    let visible := visibleEntries outcomes
    if visible.isEmpty then
      .fallthrough
    else
      .resolveVisible (visible.map fun entry => entry.2)

theorem eligible_entries_are_input_entries (owner : Nat) (candidates : List CandidateFacts)
    (entry : CandidateFacts × Nat)
    (membership : entry ∈ eligibleCandidateEntries owner candidates) :
    entry ∈ candidates.zipIdx := by
  exact (List.mem_filter.mp membership).1

theorem qualified_empty_requests_short_lookup (owner : Nat) (candidates : List CandidateFacts)
    (empty : eligibleCandidateEntries owner candidates = []) :
    candidatePlan .qualified owner candidates = .shortNameFallback := by
  simp [candidatePlan, empty]

theorem short_name_empty_has_no_candidates (owner : Nat) (candidates : List CandidateFacts)
    (empty : eligibleCandidateEntries owner candidates = []) :
    candidatePlan .shortName owner candidates = .noCandidates := by
  simp [candidatePlan, empty]

theorem existing_first_invisible_is_diagnostic (outcomes : List VisibilityOutcome)
    (entry : VisibilityOutcome × Nat)
    (first : firstInvisibleEntry outcomes = some entry) :
    visibilityPlan outcomes = .diagnoseInvisible entry.2 := by
  simp [visibilityPlan, first]

theorem static_predicate_requires_owner_signature_and_no_receiver
    (owner : Nat) (candidate : CandidateFacts) :
    eligibleCandidate owner candidate = true ↔
      candidate.symbolPresent = true ∧
      candidate.isFunction = true ∧
      candidate.parent = some owner ∧
      candidate.hasSignature = true ∧
      candidate.receiverTypeAbsent = true := by
  simp [eligibleCandidate, Bool.and_eq_true, beq_iff_eq, and_assoc]

theorem qualified_hit_never_falls_back
    (owner : Nat) (candidates : List CandidateFacts)
    (hNonEmpty : eligibleCandidateEntries owner candidates ≠ []) :
    candidatePlan .qualified owner candidates =
      .candidates ((eligibleCandidateEntries owner candidates).map fun entry => entry.2) := by
  unfold candidatePlan
  cases hElig : eligibleCandidateEntries owner candidates with
  | nil => exact absurd hElig hNonEmpty
  | cons head tail => simp

theorem qualified_empty_falls_back (owner : Nat) :
    candidatePlan .qualified owner [] = .shortNameFallback := by
  simp [candidatePlan, eligibleCandidateEntries]

theorem short_name_empty_is_terminal (owner : Nat) :
    candidatePlan .shortName owner [] = .noCandidates := by
  simp [candidatePlan, eligibleCandidateEntries]

private theorem find?_zipIdx_of_mem {α : Type} (xs : List α) (p : α → Bool) (start : Nat)
    (hMem : ∃ x ∈ xs, p x = true) :
    ∃ entry, (xs.zipIdx start).find? (fun e => p e.1) = some entry := by
  induction xs generalizing start with
  | nil =>
    rcases hMem with ⟨_, hIn, _⟩
    simp at hIn
  | cons x rest ih =>
    simp only [List.zipIdx_cons, List.find?_cons]
    cases hp : p x with
    | true => exact ⟨(x, start), rfl⟩
    | false =>
      have hRest : ∃ y ∈ rest, p y = true := by
        rcases hMem with ⟨y, hIn, hy⟩
        simp only [List.mem_cons] at hIn
        rcases hIn with rfl | hInRest
        · rw [hp] at hy; contradiction
        · exact ⟨y, hInRest, hy⟩
      exact ih (start + 1) hRest

theorem invisible_wins_over_visible (outcomes : List VisibilityOutcome)
    (hInv : .invisible ∈ outcomes) :
    ∃ index, visibilityPlan outcomes = .diagnoseInvisible index := by
  have hFind := find?_zipIdx_of_mem outcomes (fun o => o == .invisible) 0
    ⟨.invisible, hInv, by simp⟩
  rcases hFind with ⟨entry, hEntry⟩
  exact ⟨entry.2, existing_first_invisible_is_diagnostic outcomes entry hEntry⟩

private theorem find?_zipIdx_none_of_all_false {α : Type} (xs : List α) (p : α → Bool) (start : Nat)
    (hAll : ∀ x ∈ xs, p x = false) :
    (xs.zipIdx start).find? (fun e => p e.1) = none := by
  induction xs generalizing start with
  | nil => rfl
  | cons x rest ih =>
    have hx : p x = false := hAll x (by simp)
    have hRest : ∀ y ∈ rest, p y = false := fun y hy => hAll y (by simp [hy])
    simp [List.zipIdx_cons, hx, ih (start + 1) hRest]

private theorem filter_zipIdx_empty_of_all_false {α : Type} (xs : List α) (p : α → Bool) (start : Nat)
    (hAll : ∀ x ∈ xs, p x = false) :
    (xs.zipIdx start).filter (fun e => p e.1) = [] := by
  induction xs generalizing start with
  | nil => rfl
  | cons x rest ih =>
    have hx : p x = false := hAll x (by simp)
    have hRest : ∀ y ∈ rest, p y = false := fun y hy => hAll y (by simp [hy])
    simp [List.zipIdx_cons, hx, ih (start + 1) hRest]

theorem visible_indices_preserve_candidate_order (outcomes : List VisibilityOutcome)
    (hNoInv : ∀ o ∈ outcomes, o ≠ .invisible)
    (hNonEmpty : visibleEntries outcomes ≠ []) :
    visibilityPlan outcomes = .resolveVisible ((visibleEntries outcomes).map fun entry => entry.2) := by
  have hNone : firstInvisibleEntry outcomes = none := by
    unfold firstInvisibleEntry
    exact find?_zipIdx_none_of_all_false outcomes (fun o => o == .invisible) 0 (by
      intro o ho
      simp [hNoInv o ho])
  unfold visibilityPlan
  rw [hNone]
  cases hVis : visibleEntries outcomes with
  | nil => exact absurd hVis hNonEmpty
  | cons head tail => simp

theorem elided_only_tier_falls_through (outcomes : List VisibilityOutcome)
    (hElided : ∀ o ∈ outcomes, o = .elided) :
    visibilityPlan outcomes = .fallthrough := by
  have hNone : firstInvisibleEntry outcomes = none := by
    unfold firstInvisibleEntry
    exact find?_zipIdx_none_of_all_false outcomes (fun o => o == .invisible) 0 (by
      intro o ho
      rw [hElided o ho]
      rfl)
  have hEmpty : visibleEntries outcomes = [] := by
    unfold visibleEntries
    exact filter_zipIdx_empty_of_all_false outcomes (fun o => o == .visible) 0 (by
      intro o ho
      rw [hElided o ho]
      rfl)
  simp [visibilityPlan, hNone, hEmpty]

end ParserProofs.StaticMethodTier

end
