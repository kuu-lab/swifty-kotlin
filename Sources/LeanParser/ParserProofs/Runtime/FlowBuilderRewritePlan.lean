/-
Word-ABI request and result for Flow builder lowering decisions.
-/
import ParserProofs.FlowBuilderRewritePlan

namespace ParserProofs.Runtime.FlowBuilderRewritePlan

structure Input where
  callee : UInt64
  hasSymbol : UInt64
  symbolResolved : UInt64
  symbolSynthetic : UInt64
  symbolSourceBacked : UInt64
  externalLink : UInt64
  argumentCount : UInt64
  hasResult : UInt64

structure Result where
  bridge : UInt64
  appendEnvironmentArgument : UInt64
  trackResultAsFlow : UInt64

private def decodeCallee (tag : UInt64) : ParserProofs.FlowBuilderCallee :=
  match tag with
  | 1 => .flow
  | 2 => .channelFlow
  | 3 => .callbackFlow
  | 4 => .channelFlowBridge
  | 5 => .callbackFlowBridge
  | _ => .other

private def decodeExternalLink (tag : UInt64) : ParserProofs.FlowBuilderExternalLink :=
  match tag with
  | 1 => .sourceBacked
  | 2 => .channelFlowBridge
  | 3 => .callbackFlowBridge
  | 4 => .other
  | _ => .none

private def encodeBridge : ParserProofs.FlowBuilderBridge → UInt64
  | .none => 0
  | .flow => 1
  | .channelFlow => 2
  | .callbackFlow => 3

-- @describe word
def run (input : Input) : Result :=
  let semantic : ParserProofs.FlowBuilderRewriteInput := {
    callee := decodeCallee input.callee
    hasSymbol := input.hasSymbol != 0
    symbolResolved := input.symbolResolved != 0
    symbolSynthetic := input.symbolSynthetic != 0
    symbolSourceBacked := input.symbolSourceBacked != 0
    externalLink := decodeExternalLink input.externalLink
    argumentCount := input.argumentCount.toNat
    hasResult := input.hasResult != 0
  }
  let decision := ParserProofs.flowBuilderRewriteDecision semantic
  {
    bridge := encodeBridge decision.bridge
    appendEnvironmentArgument := if decision.appendEnvironmentArgument then 1 else 0
    trackResultAsFlow := if decision.trackResultAsFlow then 1 else 0
  }

end ParserProofs.Runtime.FlowBuilderRewritePlan
