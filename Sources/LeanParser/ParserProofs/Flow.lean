import Std.Data.HashMap
import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs

inductive FlowBuilderCallee where
  | other
  | flow
  | channelFlow
  | callbackFlow
  | channelFlowBridge
  | callbackFlowBridge
  deriving DecidableEq, Repr

inductive FlowBuilderExternalLink where
  | none
  | sourceBacked
  | channelFlowBridge
  | callbackFlowBridge
  | other
  deriving DecidableEq, Repr

inductive FlowBuilderBridge where
  | none
  | flow
  | channelFlow
  | callbackFlow
  deriving DecidableEq, Repr

structure FlowBuilderRewriteInput where
  callee : FlowBuilderCallee
  hasSymbol : Bool
  symbolResolved : Bool
  symbolSynthetic : Bool
  symbolSourceBacked : Bool
  externalLink : FlowBuilderExternalLink
  argumentCount : Nat
  hasResult : Bool
  deriving DecidableEq, Repr

structure FlowBuilderRewriteDecision where
  bridge : FlowBuilderBridge
  appendEnvironmentArgument : Bool
  trackResultAsFlow : Bool
  deriving DecidableEq, Repr

def flowBuilderHasRealDeclaration (input : FlowBuilderRewriteInput) : Bool :=
  input.symbolResolved &&
    (!input.symbolSynthetic ||
      (input.symbolSourceBacked &&
        (input.externalLink == .none || input.externalLink == .sourceBacked)))

def flowBuilderSelectedBridge (input : FlowBuilderRewriteInput) : FlowBuilderBridge :=
  if input.argumentCount != 1 then
    .none
  else
    match input.callee with
    | .flow => if flowBuilderHasRealDeclaration input then .none else .flow
    | .channelFlow =>
        if input.hasSymbol && input.externalLink == .channelFlowBridge then .channelFlow else .none
    | .callbackFlow =>
        if input.hasSymbol && input.externalLink == .callbackFlowBridge then .callbackFlow else .none
    | .channelFlowBridge => .channelFlow
    | .callbackFlowBridge => .callbackFlow
    | .other => .none

def flowBuilderRewriteDecision (input : FlowBuilderRewriteInput) : FlowBuilderRewriteDecision :=
  let bridge := flowBuilderSelectedBridge input
  let rewrites := bridge != .none
  {
    bridge := bridge
    appendEnvironmentArgument := rewrites
    trackResultAsFlow := rewrites && input.hasResult
  }

theorem unresolved_flow_builder_uses_runtime_bridge (input : FlowBuilderRewriteInput)
    (callee : input.callee = .flow)
    (arity : input.argumentCount = 1)
    (unresolved : input.symbolResolved = false) :
    flowBuilderSelectedBridge input = .flow := by
  simp [flowBuilderSelectedBridge, callee, arity, flowBuilderHasRealDeclaration, unresolved]

theorem real_flow_builder_declaration_is_preserved (input : FlowBuilderRewriteInput)
    (callee : input.callee = .flow)
    (arity : input.argumentCount = 1)
    (resolved : input.symbolResolved = true)
    (notSynthetic : input.symbolSynthetic = false) :
    flowBuilderSelectedBridge input = .none := by
  simp [flowBuilderSelectedBridge, callee, arity, flowBuilderHasRealDeclaration, resolved, notSynthetic]

theorem synthetic_source_flow_declaration_is_preserved (input : FlowBuilderRewriteInput)
    (callee : input.callee = .flow)
    (arity : input.argumentCount = 1)
    (resolved : input.symbolResolved = true)
    (synthetic : input.symbolSynthetic = true)
    (sourceBacked : input.symbolSourceBacked = true)
    (link : input.externalLink = .none ∨ input.externalLink = .sourceBacked) :
    flowBuilderSelectedBridge input = .none := by
  simp [flowBuilderSelectedBridge, callee, arity, flowBuilderHasRealDeclaration, resolved, synthetic, sourceBacked, link]

theorem channel_flow_requires_matching_resolved_link (input : FlowBuilderRewriteInput)
    (callee : input.callee = .channelFlow)
    (arity : input.argumentCount = 1)
    (hasSymbol : input.hasSymbol = true)
    (link : input.externalLink = .channelFlowBridge) :
    flowBuilderSelectedBridge input = .channelFlow := by
  simp [flowBuilderSelectedBridge, callee, arity, hasSymbol, link]

theorem callback_flow_requires_matching_resolved_link (input : FlowBuilderRewriteInput)
    (callee : input.callee = .callbackFlow)
    (arity : input.argumentCount = 1)
    (hasSymbol : input.hasSymbol = true)
    (link : input.externalLink = .callbackFlowBridge) :
    flowBuilderSelectedBridge input = .callbackFlow := by
  simp [flowBuilderSelectedBridge, callee, arity, hasSymbol, link]

theorem flow_builder_ignores_unresolved_shadow (input : FlowBuilderRewriteInput)
    (callee : input.callee = .channelFlow)
    (arity : input.argumentCount = 1)
    (noSymbol : input.hasSymbol = false) :
    flowBuilderSelectedBridge input = .none := by
  simp [flowBuilderSelectedBridge, callee, arity, noSymbol]

theorem one_argument_is_required (input : FlowBuilderRewriteInput)
    (arity : input.argumentCount ≠ 1) :
    flowBuilderSelectedBridge input = .none := by
  simp [flowBuilderSelectedBridge, arity]

theorem bridge_rewrite_appends_environment_and_tracks_result (input : FlowBuilderRewriteInput)
    (bridge : flowBuilderSelectedBridge input ≠ .none) :
    (flowBuilderRewriteDecision input).appendEnvironmentArgument = true := by
  simp [flowBuilderRewriteDecision, bridge]

theorem bridge_result_is_tracked_only_when_present (input : FlowBuilderRewriteInput)
    (bridge : flowBuilderSelectedBridge input ≠ .none) :
    (flowBuilderRewriteDecision input).trackResultAsFlow = input.hasResult := by
  simp [flowBuilderRewriteDecision, bridge]

end ParserProofs

namespace ParserProofs.FlowHandleConsumePlan

structure Input where
  isSymbolBacked : Bool
  remainingConsumes : Option Nat
  isLiveAfter : Bool
deriving DecidableEq, Repr

structure Decision where
  retainForConsume : Bool
  updatedRemainingConsumes : Option Nat
  releaseAfterConsume : Bool
deriving DecidableEq, Repr

def plan (input : Input) : Decision :=
  if input.isSymbolBacked then
    { retainForConsume := true
      updatedRemainingConsumes := none
      releaseAfterConsume := true }
  else
    match input.remainingConsumes with
    | some count =>
      if count == 0 then
        { retainForConsume := false
          updatedRemainingConsumes := none
          releaseAfterConsume := false }
      else
        let remaining := count - 1
        { retainForConsume := false
          updatedRemainingConsumes := some remaining
          releaseAfterConsume := remaining == 0 && !input.isLiveAfter }
    | none =>
      { retainForConsume := false
        updatedRemainingConsumes := none
        releaseAfterConsume := false }

end ParserProofs.FlowHandleConsumePlan

namespace ParserProofs.FlowOwnershipPlan

structure Family where
  root : Nat
  aliases : Array Nat

structure LiveOut where
  familyIndex : Nat
  values : Array Nat

def eligibleRootPositions (families : Array Family) (escaped : Array Nat) (sites : Array LiveOut) : Array Nat := Id.run do
  let mut escapedSet : Std.HashSet Nat := {}
  for value in escaped do
    escapedSet := escapedSet.insert value
  let mut sitesByFamily : Std.HashMap Nat (List LiveOut) := {}
  for site in sites do
    let familySites : List LiveOut := sitesByFamily.getD site.familyIndex []
    sitesByFamily := sitesByFamily.insert site.familyIndex (site :: familySites)
  let mut eligible := #[]
  for index in [0:families.size] do
    let family := families.getD index ⟨0, #[]⟩
    let mut aliasSet : Std.HashSet Nat := {}
    for alias in family.aliases do
      aliasSet := aliasSet.insert alias
    let escapes := family.aliases.any escapedSet.contains
    let familySites : List LiveOut := sitesByFamily.getD index []
    let outstanding := familySites.any fun site =>
      site.values.any fun value =>
        value != family.root && aliasSet.contains value
    if !escapes && !outstanding then
      eligible := eligible.push index
  return eligible

end ParserProofs.FlowOwnershipPlan

namespace ParserProofs

inductive FlowRewriteCallee where
  | other
  | flowCreate
  | flowEmit
  | flowCollect
  | flowCollectLatest
  | flowToList
  | flowFirst
  | flowSingle
  deriving DecidableEq, Repr

def decodeFlowRewriteCallee (tag : UInt8) : FlowRewriteCallee :=
  match tag with
  | 1 => .flowCreate
  | 2 => .flowEmit
  | 3 => .flowCollect
  | 4 => .flowCollectLatest
  | 5 => .flowToList
  | 6 => .flowFirst
  | 7 => .flowSingle
  | _ => .other

def isKnownFlowBridge : FlowRewriteCallee → Bool
  | .flowCreate | .flowEmit | .flowCollect | .flowCollectLatest |
    .flowToList | .flowFirst | .flowSingle => true
  | .other => false

structure FlowRewriteInput where
  hasSymbol : UInt8
  symbolIsSynthetic : UInt8
  symbolIsSourceBacked : UInt8
  linkNameIsSourceBacked : UInt8
  calleeTag : UInt8
  argumentCount : UInt8
  hasIntegerRuntimeTag : UInt8
  runtimeTag : UInt8
  deriving DecidableEq, Repr

structure FlowRewriteDecision where
  isRewriteCandidate : Bool
  isTransformEmitCall : Bool
  deriving DecidableEq, Repr

def hasRealDeclaration (input : FlowRewriteInput) : Bool :=
  input.hasSymbol != 0 &&
    (input.symbolIsSynthetic == 0 ||
      (input.symbolIsSourceBacked != 0 && input.linkNameIsSourceBacked != 0))

def isFlowRewriteCandidate (input : FlowRewriteInput) : Bool :=
  isKnownFlowBridge (decodeFlowRewriteCallee input.calleeTag) || !hasRealDeclaration input

def isTransformRuntimeTag (tag : UInt8) : Bool :=
  tag == 1 || tag == 2 || tag == 3 ||
    (tag >= 6 && tag <= 8) || (tag >= 11 && tag <= 18)

def isFlowTransformEmitCall (input : FlowRewriteInput) : Bool :=
  decodeFlowRewriteCallee input.calleeTag == .flowEmit &&
    input.argumentCount == 3 &&
    input.hasIntegerRuntimeTag != 0 &&
    isTransformRuntimeTag input.runtimeTag

def flowRewriteDecision (input : FlowRewriteInput) : FlowRewriteDecision := {
  isRewriteCandidate := isFlowRewriteCandidate input
  isTransformEmitCall := isFlowTransformEmitCall input
}

theorem known_bridge_is_always_a_rewrite_candidate (input : FlowRewriteInput)
    (h : isKnownFlowBridge (decodeFlowRewriteCallee input.calleeTag) = true) :
    isFlowRewriteCandidate input = true := by
  simp [isFlowRewriteCandidate, h]

theorem real_non_bridge_declaration_is_preserved (input : FlowRewriteInput)
    (hbridge : isKnownFlowBridge (decodeFlowRewriteCallee input.calleeTag) = false)
    (hreal : hasRealDeclaration input = true) :
    isFlowRewriteCandidate input = false := by
  simp [isFlowRewriteCandidate, hbridge, hreal]

theorem transform_emit_requires_three_arguments (input : FlowRewriteInput)
    (h : input.argumentCount != 3) :
    isFlowTransformEmitCall input = false := by
  have hneq : input.argumentCount ≠ 3 := by
    intro heq
    rw [heq] at h
    simp at h
  simp [isFlowTransformEmitCall, hneq]

theorem transform_emit_rejects_unrecognized_runtime_tags (input : FlowRewriteInput)
    (h : isTransformRuntimeTag input.runtimeTag = false) :
    isFlowTransformEmitCall input = false := by
  simp [isFlowTransformEmitCall, h]

theorem transform_emit_rejects_non_integer_runtime_tags (input : FlowRewriteInput)
    (h : input.hasIntegerRuntimeTag = 0) :
    isFlowTransformEmitCall input = false := by
  simp [isFlowTransformEmitCall, h]

end ParserProofs

section

/- Original module: FlowArgumentToCollect. -/
set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.FlowArgumentClosure

structure Input where
  nodeCount : Nat
  seeds : List Nat
  producerInputs : Array (List Nat)
  containerWrites : Array (List Nat)

def Valid (input : Input) : Prop :=
  (∀ seed, seed ∈ input.seeds → seed < input.nodeCount) ∧
    input.producerInputs.size = input.nodeCount ∧
    input.containerWrites.size = input.nodeCount ∧
    (∀ source target, source < input.nodeCount →
      target ∈ input.producerInputs[source]?.getD [] → target < input.nodeCount) ∧
    ∀ source target, source < input.nodeCount →
      target ∈ input.containerWrites[source]?.getD [] → target < input.nodeCount

def dependenciesAt (input : Input) (node : Nat) : List Nat :=
  input.producerInputs[node]?.getD [] ++ input.containerWrites[node]?.getD []

inductive BackwardReachable (input : Input) : Nat → Prop where
  | seed : seed ∈ input.seeds → seed < input.nodeCount → BackwardReachable input seed
  | edge : BackwardReachable input source → target ∈ dependenciesAt input source →
      target < input.nodeCount → BackwardReachable input target

private def Marked (visited : Array Bool) (node : Nat) : Prop :=
  visited[node]? = some true

private def Covered (pending : List Nat) (visited : Array Bool) (node : Nat) : Prop :=
  Marked visited node ∨ node ∈ pending

private theorem mark_decreases {visited : Array Bool} {node : Nat}
    (bound : node < visited.size) (unseen : visited[node] = false) :
    (visited.set node true).count false < visited.count false := by
  have positive : 1 ≤ visited.count false := by
    simpa only [unseen, beq_self_eq_true, ite_true] using Array.boole_getElem_le_count (a := false) bound
  rw [Array.count_set bound]
  change visited.count false - (if (visited[node] == false) then 1 else 0) + 0 < visited.count false
  simp only [unseen, beq_self_eq_true, ite_true, Nat.add_zero]
  omega

-- Expanding a node removes one false mark. Skipping a repeat removes one work item.
private def visit (input : Input) (pending : List Nat) (visited : Array Bool) : Array Bool :=
  match pending with
  | [] => visited
  | node :: rest =>
    if bound : node < visited.size then
      if unseen : visited[node] = false then
        visit input (dependenciesAt input node ++ rest) (visited.set node true)
      else
        visit input rest visited
    else
      visit input rest visited
termination_by (visited.count false, pending.length)
decreasing_by
  · exact Prod.Lex.left _ _ (mark_decreases bound unseen)
  · exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.right _ (by simp)

private structure Invariant (input : Input) (pending : List Nat) (visited : Array Bool) : Prop where
  size : visited.size = input.nodeCount
  seeds : ∀ seed, seed ∈ input.seeds → seed < input.nodeCount → Covered pending visited seed
  sound : ∀ {node}, Covered pending visited node → node < input.nodeCount → BackwardReachable input node
  closed : ∀ {source target}, Marked visited source → target ∈ dependenciesAt input source →
    target < input.nodeCount → Covered pending visited target

private theorem marked_set {visited : Array Bool} {node other : Nat}
    (bound : node < visited.size) :
    Marked (visited.set node true) other ↔ other = node ∨ Marked visited other := by
  by_cases equal : other = node
  · subst other
    simp [Marked, bound]
  · simp [Marked, Array.getElem?_set_ne bound (Ne.symm equal), equal]

private theorem Invariant.expand {input : Input} {node : Nat} {rest : List Nat} {visited : Array Bool}
    (inv : Invariant input (node :: rest) visited) (bound : node < visited.size) :
    Invariant input (dependenciesAt input node ++ rest) (visited.set node true) := by
  have advance {other : Nat} (covered : Covered (node :: rest) visited other) :
      Covered (dependenciesAt input node ++ rest) (visited.set node true) other := by
    simp only [Covered, marked_set bound, List.mem_cons, List.mem_append] at *
    rcases covered with marked | equal | pending
    · exact Or.inl (Or.inr marked)
    · exact Or.inl (Or.inl equal)
    · exact Or.inr (Or.inr pending)
  have reached : BackwardReachable input node :=
    inv.sound (Or.inr (by simp)) (inv.size ▸ bound)
  refine ⟨by simpa using inv.size, fun seed hSeed hBound => advance (inv.seeds seed hSeed hBound), ?_, ?_⟩
  · intro other covered valid
    simp only [Covered, marked_set bound, List.mem_append] at covered
    rcases covered with (equal | marked) | edge | pending
    · exact equal ▸ reached
    · exact inv.sound (Or.inl marked) valid
    · exact .edge reached edge valid
    · exact inv.sound (Or.inr (List.mem_cons_of_mem _ pending)) valid
  · intro source target marked edge valid
    rcases (marked_set bound).mp marked with equal | old
    · exact Or.inr (List.mem_append_left _ (equal ▸ edge))
    · exact advance (inv.closed old edge valid)

private theorem Invariant.skip {input : Input} {node : Nat} {rest : List Nat} {visited : Array Bool}
    (inv : Invariant input (node :: rest) visited)
    (already : node < input.nodeCount → Marked visited node) : Invariant input rest visited := by
  have discard {other : Nat} (valid : other < input.nodeCount)
      (covered : Covered (node :: rest) visited other) : Covered rest visited other := by
    rcases covered with marked | pending
    · exact Or.inl marked
    · rcases List.mem_cons.mp pending with equal | tail
      · exact Or.inl (equal ▸ already (equal ▸ valid))
      · exact Or.inr tail
  refine ⟨inv.size, fun seed hSeed hBound => discard hBound (inv.seeds seed hSeed hBound), ?_, ?_⟩
  · intro other covered valid
    rcases covered with marked | pending
    · exact inv.sound (Or.inl marked) valid
    · exact inv.sound (Or.inr (List.mem_cons_of_mem _ pending)) valid
  · intro source target marked edge valid
    exact discard valid (inv.closed marked edge valid)

private theorem visit_invariant (input : Input) (pending : List Nat) (visited : Array Bool) :
    Invariant input pending visited → Invariant input [] (visit input pending visited) := by
  fun_induction visit with
  | case1 visited => exact id
  | case2 visited node rest bound unseen ih =>
    intro inv
    exact ih (inv.expand bound)
  | case3 visited node rest bound seen ih =>
    intro inv
    have marked := Bool.of_not_eq_false seen
    exact ih (inv.skip (fun _ => by simpa [Marked, bound] using marked))
  | case4 visited node rest bound ih =>
    intro inv
    exact ih (inv.skip (fun valid => (bound (inv.size.symm ▸ valid)).elim))

private def initial (input : Input) : Array Bool :=
  Array.replicate input.nodeCount false

private theorem initial_invariant (input : Input) (valid : Valid input) :
    Invariant input input.seeds (initial input) := by
  refine ⟨by simp [initial], fun seed hSeed _ => Or.inr hSeed, ?_, ?_⟩
  · intro node covered bound
    rcases covered with marked | pending
    · simp [Marked, initial, bound] at marked
    · exact .seed pending (valid.1 node pending)
  · intro source target marked
    by_cases sourceBound : source < input.nodeCount
    · simp [Marked, initial, sourceBound] at marked
    · simp [Marked, initial, sourceBound] at marked

def reachableNodes (input : Input) : List Nat :=
  let visited := visit input input.seeds (initial input)
  (List.range input.nodeCount).filter fun node => visited[node]?.getD false

theorem mem_reachableNodes {input : Input} {node : Nat} (valid : Valid input) :
    node ∈ reachableNodes input ↔ BackwardReachable input node := by
  have inv := visit_invariant input input.seeds (initial input) (initial_invariant input valid)
  have mark_iff {i : Nat} (inBounds : i < input.nodeCount) :
      (visit input input.seeds (initial input))[i]?.getD false = true ↔
      Marked (visit input input.seeds (initial input)) i := by
    simp [Marked, show i < (visit input input.seeds (initial input)).size from inv.size.symm ▸ inBounds]
  simp only [reachableNodes, List.mem_filter, List.mem_range]
  constructor
  · rintro ⟨inBounds, mark⟩
    exact inv.sound (Or.inl ((mark_iff inBounds).mp mark)) inBounds
  · intro reached
    have closed {i : Nat} (h : BackwardReachable input i) :
        i < input.nodeCount ∧ Marked (visit input input.seeds (initial input)) i := by
      induction h with
      | seed hSeed hBound =>
          exact ⟨hBound, by simpa [Covered] using inv.seeds _ hSeed hBound⟩
      | edge _ edge targetBound ih =>
          exact ⟨targetBound, by simpa [Covered] using inv.closed ih.2 edge targetBound⟩
    obtain ⟨inBounds, marked⟩ := closed reached
    exact ⟨inBounds, (mark_iff inBounds).mpr marked⟩

theorem reachableNodes_sorted (input : Input) : (reachableNodes input).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem reachableNodes_nodup (input : Input) : (reachableNodes input).Nodup :=
  (reachableNodes_sorted input).imp Nat.ne_of_lt

theorem reachableNodes_empty_without_seeds (producerInputs containerWrites : Array (List Nat)) :
    reachableNodes ⟨0, [], producerInputs, containerWrites⟩ = [] := rfl

/-- A value flowing into the producer of a reachable value is itself in the
backward closure. -/
theorem producerInput_reachable {input : Input} {source target : Nat}
    (reached : BackwardReachable input source)
    (inputEdge : target ∈ input.producerInputs[source]?.getD [])
    (bound : target < input.nodeCount) : BackwardReachable input target :=
  .edge reached (List.mem_append_left _ inputEdge) bound

/-- A value written into a reachable container is itself in the backward
closure. -/
theorem containerWrite_reachable {input : Input} {source target : Nat}
    (reached : BackwardReachable input source)
    (writeEdge : target ∈ input.containerWrites[source]?.getD [])
    (bound : target < input.nodeCount) : BackwardReachable input target :=
  .edge reached (List.mem_append_right _ writeEdge) bound

end ParserProofs.FlowArgumentClosure
end

section
namespace ParserProofs.FlowBuilderInference

def shouldLookupEmit (hasSession hasReceiver : Bool) (currentThis outerThis : Option UInt32) : Bool :=
  hasReceiver && (!hasSession || currentThis != outerThis)

inductive Projection where
  | invariant (type : UInt32)
  | contravariant (type : UInt32)
  | covariant (type : UInt32)
  | star

def Projection.elementType : Projection → Option UInt32
  | .invariant type | .contravariant type | .covariant type => some type
  | .star => none

inductive ElementPlan where
  | fixed (type : UInt32)
  | joinEmissions
  | noEvidence

def selectElement (preferred : Option UInt32) (projection : Option Projection)
    (hasEmissions : Bool) : ElementPlan :=
  match preferred.orElse (fun () => projection.bind Projection.elementType) with
  | some type => .fixed type
  | none => if hasEmissions then .joinEmissions else .noEvidence

theorem no_receiver (hasSession : Bool) (currentThis outerThis : Option UInt32) :
    shouldLookupEmit hasSession false currentThis outerThis = false := rfl

theorem outer_receiver (outerThis : Option UInt32) :
    shouldLookupEmit true true outerThis outerThis = false := by
  simp [shouldLookupEmit]

theorem inner_receiver (currentThis outerThis : Option UInt32) (distinct : currentThis ≠ outerThis) :
    shouldLookupEmit true true currentThis outerThis = true := by
  simp [shouldLookupEmit, distinct]

theorem preferred_wins (type : UInt32) (projection : Option Projection) (hasEmissions : Bool) :
    selectElement (some type) projection hasEmissions = .fixed type := rfl

theorem projected_type (projection : Projection) (type : UInt32)
    (concrete : projection.elementType = some type) (hasEmissions : Bool) :
    selectElement none (some projection) hasEmissions = .fixed type := by
  simp [selectElement, concrete, Option.orElse]

theorem star_defers_to_emissions (hasEmissions : Bool) :
    selectElement none (some .star) hasEmissions =
      (if hasEmissions then .joinEmissions else .noEvidence) := rfl

theorem no_type_evidence : selectElement none none false = .noEvidence := rfl

end ParserProofs.FlowBuilderInference
end

section
namespace ParserProofs.FlowCollectRouting

structure Input where
  operation : UInt64
  argumentCount : UInt64
  hasFlowHandle : Bool
  hasRealDeclaration : Bool
  deriving Repr, DecidableEq

structure Plan where
  target : UInt64
  argumentLayout : UInt64
  deriving Repr, DecidableEq

def noRewrite : Plan := ⟨0, 0⟩

def collectTarget : UInt64 := 1
def collectLatestTarget : UInt64 := 2

def appendEnvironment : UInt64 := 1
def preserveArguments : UInt64 := 2
def receiverAndDefaultEnvironment : UInt64 := 3

def directCollect : UInt64 := 0
def directCollectLatest : UInt64 := 1
def runtimeCollect : UInt64 := 2
def runtimeCollectLatest : UInt64 := 3
def memberCollect : UInt64 := 4
def memberCollectLatest : UInt64 := 5

def route (input : Input) : Plan :=
  if !input.hasFlowHandle then noRewrite
  else if input.operation == directCollect then
    if input.hasRealDeclaration then noRewrite
    else if input.argumentCount == 2 then ⟨collectTarget, appendEnvironment⟩
    else if input.argumentCount == 3 then ⟨collectTarget, preserveArguments⟩
    else noRewrite
  else if input.operation == directCollectLatest then
    if input.hasRealDeclaration then noRewrite
    else if input.argumentCount == 2 then ⟨collectLatestTarget, appendEnvironment⟩
    else if input.argumentCount == 3 then ⟨collectLatestTarget, preserveArguments⟩
    else noRewrite
  else if input.operation == runtimeCollect then
    if input.argumentCount == 2 then ⟨collectTarget, appendEnvironment⟩
    else if input.argumentCount == 3 then ⟨collectTarget, preserveArguments⟩
    else noRewrite
  else if input.operation == runtimeCollectLatest then
    if input.argumentCount == 2 then ⟨collectLatestTarget, appendEnvironment⟩
    else if input.argumentCount == 3 then ⟨collectLatestTarget, preserveArguments⟩
    else noRewrite
  else if input.operation == memberCollect then
    if input.hasRealDeclaration then noRewrite
    else if input.argumentCount == 1 then ⟨collectTarget, receiverAndDefaultEnvironment⟩
    else noRewrite
  else if input.operation == memberCollectLatest then
    if input.hasRealDeclaration then noRewrite
    else if input.argumentCount == 1 then ⟨collectLatestTarget, receiverAndDefaultEnvironment⟩
    else noRewrite
  else noRewrite

theorem missingFlowHandleDoesNotRewrite (input : Input) (missing : input.hasFlowHandle = false) :
    route input = noRewrite := by
  simp [route, missing]

theorem sourceDeclaredCollectDoesNotRewrite (argumentCount : UInt64) :
    route ⟨directCollect, argumentCount, true, true⟩ = noRewrite := by
  simp [route, directCollect]

theorem sourceDeclaredCollectLatestDoesNotRewrite (argumentCount : UInt64) :
    route ⟨directCollectLatest, argumentCount, true, true⟩ = noRewrite := by
  simp [route, directCollectLatest]

theorem sourceDeclaredMemberCollectDoesNotRewrite :
    route ⟨memberCollect, 1, true, true⟩ = noRewrite := by
  decide

theorem sourceDeclaredMemberCollectLatestDoesNotRewrite :
    route ⟨memberCollectLatest, 1, true, true⟩ = noRewrite := by
  decide

theorem unsupportedCollectArityDoesNotRewrite :
    route ⟨directCollect, 4, true, false⟩ = noRewrite := by
  decide

theorem explicitRuntimeCollectIgnoresSourceShadow :
    route ⟨runtimeCollect, 2, true, true⟩ = ⟨collectTarget, appendEnvironment⟩ := by
  decide

end ParserProofs.FlowCollectRouting
end

end
