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
