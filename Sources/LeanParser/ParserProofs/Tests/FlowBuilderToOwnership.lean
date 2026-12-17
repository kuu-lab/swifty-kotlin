import ParserProofs.Flow

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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
end

section
namespace ParserProofs.Tests.FlowHandleConsumePlan

open ParserProofs.FlowHandleConsumePlan

example : plan {
    isSymbolBacked := true
    remainingConsumes := some 2
    isLiveAfter := true
  } = {
    retainForConsume := true
    updatedRemainingConsumes := none
    releaseAfterConsume := true
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 2
    isLiveAfter := true
  } = {
    retainForConsume := false
    updatedRemainingConsumes := some 1
    releaseAfterConsume := false
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 1
    isLiveAfter := true
  } = {
    retainForConsume := false
    updatedRemainingConsumes := some 0
    releaseAfterConsume := false
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 1
    isLiveAfter := false
  } = {
    retainForConsume := false
    updatedRemainingConsumes := some 0
    releaseAfterConsume := true
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := none
    isLiveAfter := false
  } = {
    retainForConsume := false
    updatedRemainingConsumes := none
    releaseAfterConsume := false
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 0
    isLiveAfter := false
  } = {
    retainForConsume := false
    updatedRemainingConsumes := none
    releaseAfterConsume := false
  } := by decide

end ParserProofs.Tests.FlowHandleConsumePlan
end

section
namespace ParserProofs.Tests.FlowOwnershipPlan

open ParserProofs.FlowOwnershipPlan

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[] #[] = #[0] := by
  simp [eligibleRootPositions]

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[2] #[] = #[] := by
  simp +decide [eligibleRootPositions]

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[]
      #[{ familyIndex := 0, values := #[2] }] = #[] := by
  simp +decide [eligibleRootPositions]

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[]
      #[{ familyIndex := 0, values := #[0] }] = #[0] := by
  simp +decide [eligibleRootPositions]

example :
    eligibleRootPositions #[
      { root := 0, aliases := #[0, 1] },
      { root := 2, aliases := #[2, 3] }
    ] #[1] #[{ familyIndex := 1, values := #[3] }] = #[] := by
  simp +decide [eligibleRootPositions, List.range']

end ParserProofs.Tests.FlowOwnershipPlan
end
