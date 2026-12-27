import Std.Data.HashMap
import Std.Data.HashSet
import ParserProofs.CoroutineGC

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

private def dependencyGraph (input : Input) : CoroutineReachability.Graph :=
  Array.ofFn fun (node : Fin input.nodeCount) => dependenciesAt input node.val

private theorem dependencyGraph_size (input : Input) :
    (dependencyGraph input).size = input.nodeCount := by simp [dependencyGraph]

private theorem dependencyGraph_successors (input : Input) {node : Nat}
    (bound : node < input.nodeCount) :
    CoroutineReachability.successors (dependencyGraph input) node = dependenciesAt input node := by
  simp [CoroutineReachability.successors, dependencyGraph, bound]

private theorem backwardReachable_iff {input : Input} {node : Nat} :
    BackwardReachable input node ↔
      CoroutineReachability.ReachableFrom (dependencyGraph input) input.seeds node := by
  constructor
  · intro h
    induction h with
    | seed member bound =>
      exact .root member (by simpa [dependencyGraph_size] using bound)
    | @edge source target reached edge bound ih =>
      have sourceBound : source < input.nodeCount := by cases reached <;> assumption
      exact .edge ih ((dependencyGraph_successors input sourceBound).symm ▸ edge)
        (by simpa [dependencyGraph_size] using bound)
  · intro h
    induction h with
    | root member bound =>
      exact .seed member (by simpa [dependencyGraph_size] using bound)
    | @edge source target reached edge bound ih =>
      have sourceBound : source < input.nodeCount := by cases ih <;> assumption
      exact .edge ih ((dependencyGraph_successors input sourceBound) ▸ edge)
        (by simpa [dependencyGraph_size] using bound)

def reachableNodes (input : Input) : List Nat :=
  let visited := CoroutineReachability.reachableMask (dependencyGraph input) input.seeds
  (List.range input.nodeCount).filter fun node => visited[node]?.getD false

theorem mem_reachableNodes {input : Input} {node : Nat} (_valid : Valid input) :
    node ∈ reachableNodes input ↔ BackwardReachable input node := by
  simp only [reachableNodes, List.mem_filter, List.mem_range, CoroutineReachability.mem_reachableMask]
  rw [← backwardReachable_iff]
  constructor
  · exact And.right
  · intro h
    have bound : node < input.nodeCount := by cases h <;> assumption
    exact ⟨bound, h⟩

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

private def direct (target argumentCount : UInt64) : Plan :=
  if argumentCount == 2 then ⟨target, appendEnvironment⟩
  else if argumentCount == 3 then ⟨target, preserveArguments⟩
  else noRewrite

private def member (target argumentCount : UInt64) : Plan :=
  if argumentCount == 1 then ⟨target, receiverAndDefaultEnvironment⟩ else noRewrite

def route (input : Input) : Plan :=
  if !input.hasFlowHandle then noRewrite
  else if input.operation == runtimeCollect then direct collectTarget input.argumentCount
  else if input.operation == runtimeCollectLatest then direct collectLatestTarget input.argumentCount
  else if input.hasRealDeclaration then noRewrite
  else if input.operation == directCollect then direct collectTarget input.argumentCount
  else if input.operation == directCollectLatest then direct collectLatestTarget input.argumentCount
  else if input.operation == memberCollect then member collectTarget input.argumentCount
  else if input.operation == memberCollectLatest then member collectLatestTarget input.argumentCount
  else noRewrite

theorem missingFlowHandleDoesNotRewrite (input : Input) (missing : input.hasFlowHandle = false) :
    route input = noRewrite := by
  simp [route, missing]

theorem sourceDeclaredCollectDoesNotRewrite (argumentCount : UInt64) :
    route ⟨directCollect, argumentCount, true, true⟩ = noRewrite := by
  simp [route, directCollect, runtimeCollect, runtimeCollectLatest]

theorem sourceDeclaredCollectLatestDoesNotRewrite (argumentCount : UInt64) :
    route ⟨directCollectLatest, argumentCount, true, true⟩ = noRewrite := by
  simp [route, directCollectLatest, runtimeCollect, runtimeCollectLatest]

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
