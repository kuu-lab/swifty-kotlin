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

def hasRealDeclaration (input : FlowBuilderRewriteInput) : Bool :=
  input.symbolResolved &&
    (!input.symbolSynthetic ||
      (input.symbolSourceBacked &&
        (input.externalLink == .none || input.externalLink == .sourceBacked)))

def selectedBridge (input : FlowBuilderRewriteInput) : FlowBuilderBridge :=
  if input.argumentCount != 1 then
    .none
  else
    match input.callee with
    | .flow => if hasRealDeclaration input then .none else .flow
    | .channelFlow =>
        if input.hasSymbol && input.externalLink == .channelFlowBridge then .channelFlow else .none
    | .callbackFlow =>
        if input.hasSymbol && input.externalLink == .callbackFlowBridge then .callbackFlow else .none
    | .channelFlowBridge => .channelFlow
    | .callbackFlowBridge => .callbackFlow
    | .other => .none

def flowBuilderRewriteDecision (input : FlowBuilderRewriteInput) : FlowBuilderRewriteDecision :=
  let bridge := selectedBridge input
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
    selectedBridge input = .flow := by
  simp [selectedBridge, callee, arity, hasRealDeclaration, unresolved]

theorem real_flow_builder_declaration_is_preserved (input : FlowBuilderRewriteInput)
    (callee : input.callee = .flow)
    (arity : input.argumentCount = 1)
    (resolved : input.symbolResolved = true)
    (notSynthetic : input.symbolSynthetic = false) :
    selectedBridge input = .none := by
  simp [selectedBridge, callee, arity, hasRealDeclaration, resolved, notSynthetic]

theorem synthetic_source_flow_declaration_is_preserved (input : FlowBuilderRewriteInput)
    (callee : input.callee = .flow)
    (arity : input.argumentCount = 1)
    (resolved : input.symbolResolved = true)
    (synthetic : input.symbolSynthetic = true)
    (sourceBacked : input.symbolSourceBacked = true)
    (link : input.externalLink = .none ∨ input.externalLink = .sourceBacked) :
    selectedBridge input = .none := by
  simp [selectedBridge, callee, arity, hasRealDeclaration, resolved, synthetic, sourceBacked, link]

theorem channel_flow_requires_matching_resolved_link (input : FlowBuilderRewriteInput)
    (callee : input.callee = .channelFlow)
    (arity : input.argumentCount = 1)
    (hasSymbol : input.hasSymbol = true)
    (link : input.externalLink = .channelFlowBridge) :
    selectedBridge input = .channelFlow := by
  simp [selectedBridge, callee, arity, hasSymbol, link]

theorem callback_flow_requires_matching_resolved_link (input : FlowBuilderRewriteInput)
    (callee : input.callee = .callbackFlow)
    (arity : input.argumentCount = 1)
    (hasSymbol : input.hasSymbol = true)
    (link : input.externalLink = .callbackFlowBridge) :
    selectedBridge input = .callbackFlow := by
  simp [selectedBridge, callee, arity, hasSymbol, link]

theorem flow_builder_ignores_unresolved_shadow (input : FlowBuilderRewriteInput)
    (callee : input.callee = .channelFlow)
    (arity : input.argumentCount = 1)
    (noSymbol : input.hasSymbol = false) :
    selectedBridge input = .none := by
  simp [selectedBridge, callee, arity, noSymbol]

theorem one_argument_is_required (input : FlowBuilderRewriteInput)
    (arity : input.argumentCount ≠ 1) :
    selectedBridge input = .none := by
  simp [selectedBridge, arity]

theorem bridge_rewrite_appends_environment_and_tracks_result (input : FlowBuilderRewriteInput)
    (bridge : selectedBridge input ≠ .none) :
    (flowBuilderRewriteDecision input).appendEnvironmentArgument = true := by
  simp [flowBuilderRewriteDecision, bridge]

theorem bridge_result_is_tracked_only_when_present (input : FlowBuilderRewriteInput)
    (bridge : selectedBridge input ≠ .none) :
    (flowBuilderRewriteDecision input).trackResultAsFlow = input.hasResult := by
  simp [flowBuilderRewriteDecision, bridge]

end ParserProofs
