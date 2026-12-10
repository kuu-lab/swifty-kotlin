import ParserProofs.FlowBuilderRewritePlan

namespace ParserProofs.Tests.FlowBuilderRewritePlan

private def baseInput : ParserProofs.FlowBuilderRewriteInput := {
  callee := .other
  hasSymbol := false
  symbolResolved := false
  symbolSynthetic := false
  symbolSourceBacked := false
  externalLink := .none
  argumentCount := 1
  hasResult := true
}

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .flow } = .flow := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .channelFlow } = .none := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge {
    baseInput with
    callee := .channelFlow
    hasSymbol := true
    symbolResolved := true
    symbolSynthetic := false
    symbolSourceBacked := true
    externalLink := .channelFlowBridge
  } = .channelFlow := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge {
    baseInput with
    callee := .callbackFlow
    hasSymbol := true
    symbolResolved := true
    symbolSynthetic := false
    symbolSourceBacked := true
    externalLink := .callbackFlowBridge
  } = .callbackFlow := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge {
    baseInput with
    callee := .channelFlow
    hasSymbol := true
    symbolResolved := true
    externalLink := .callbackFlowBridge
  } = .none := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge {
    baseInput with
    callee := .flow
    hasSymbol := true
    symbolResolved := true
    symbolSynthetic := false
  } = .none := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge {
    baseInput with
    callee := .flow
    hasSymbol := true
    symbolResolved := true
    symbolSynthetic := true
    symbolSourceBacked := true
    externalLink := .none
  } = .none := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .channelFlowBridge } = .channelFlow := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .callbackFlowBridge } = .callbackFlow := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .channelFlowBridge, argumentCount := 2 } = .none := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .flow, argumentCount := 0 } = .none := by
  rfl

example : (ParserProofs.flowBuilderRewriteDecision { baseInput with callee := .flow }).trackResultAsFlow = true := by
  rfl

example : (ParserProofs.flowBuilderRewriteDecision {
    baseInput with callee := .flow, hasResult := false
  }).trackResultAsFlow = false := by
  rfl

end ParserProofs.Tests.FlowBuilderRewritePlan
