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
