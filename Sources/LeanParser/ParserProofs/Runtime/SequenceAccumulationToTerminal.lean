import ParserProofs.SequenceAccumulationToTerminal

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.SequenceAccumulationRewritePlan

structure ScalarInput where
  operationCode : UInt8
  isTrackedRuntimeSequence : UInt8
  argumentCount : UInt8

structure ScalarResult where
  action : UInt8
  closureEnvironment : UInt8

private def operationTag : ParserProofs.SequenceAccumulationRewritePlan.Operation → UInt8
  | .reduceIndexed => 1
  | .reduceIndexedOrNull => 2

private def environmentTag : ParserProofs.SequenceAccumulationRewritePlan.ClosureEnvironment → UInt8
  | .synthesizeZero => 0
  | .forwardArgument => 1

-- @describe scalar ParserProofs.Runtime.SequenceAccumulationRewritePlan.run
def run (input : ScalarInput) : ScalarResult :=
  match ParserProofs.SequenceAccumulationRewritePlan.select
    (input.isTrackedRuntimeSequence != 0) input.operationCode input.argumentCount.toNat with
  | none => ⟨0, 0⟩
  | some plan => ⟨operationTag plan.operation, environmentTag plan.closureEnvironment⟩

end ParserProofs.Runtime.SequenceAccumulationRewritePlan
end

section
namespace ParserProofs.Runtime.SequencePipelineRewritePlan

structure Input where
  symbolOperationCode : UInt8
  calleeOperationCode : UInt8
  hasSymbol : UInt8
  sourceBacked : UInt8
  runtimeBox : UInt8
  receiverIsArray : UInt8
  argumentCount : UInt8
  lambdaHasCapture : UInt8
  hasThrownResult : UInt8

structure Result where
  operationCode : UInt8
  useRuntimeBridge : UInt8
  lambdaContext : UInt8
  forwardThrownResult : UInt8

private def boolOf (tag : UInt8) : Bool := tag != 0

-- @describe scalar ParserProofs.Runtime.SequencePipelineRewritePlan.run
def run (input : Input) : Result :=
  let decision := ParserProofs.SequencePipelineRewrite.plan {
    symbolOperation := input.symbolOperationCode
    calleeOperation := input.calleeOperationCode
    hasSymbol := boolOf input.hasSymbol
    sourceBacked := boolOf input.sourceBacked
    runtimeBox := boolOf input.runtimeBox
    receiverIsArray := boolOf input.receiverIsArray
    argumentCount := input.argumentCount
    lambdaHasCapture := boolOf input.lambdaHasCapture
    hasThrownResult := boolOf input.hasThrownResult
  }
  {
    operationCode := ParserProofs.SequencePipelineRewrite.operationCode decision.operation
    useRuntimeBridge := if decision.useRuntimeBridge then 1 else 0
    lambdaContext := match decision.lambdaContext with
      | .unused => 0
      | .empty => 1
      | .captured => 2
    forwardThrownResult := if decision.forwardThrownResult then 1 else 0
  }

end ParserProofs.Runtime.SequencePipelineRewritePlan
end

section
namespace ParserProofs.Runtime.SequenceTerminalRewrite

open ParserProofs.SequenceTerminalRewrite

structure Input where
  operation : UInt8
  sequenceReceiver : UInt8
  arrayReceiver : UInt8
  rangeReceiver : UInt8
  ulongRangeReceiver : UInt8
  charRangeReceiver : UInt8
  deriving DecidableEq

structure Result where
  plan : UInt8
  deriving DecidableEq

def operationOfCode (code : UInt8) : Operation :=
  match code with
  | 1 => .toList
  | 2 => .reversed
  | 3 => .asReversed
  | _ => .unknown

def actionCode : ParserProofs.SequenceTerminalRewrite.Action → UInt8
  | .none => 0
  | .sequenceToList => 1
  | .arrayToList => 2
  | .rangeToList => 3
  | .charRangeToList => 4
  | .rangeReversed => 5

-- @describe scalar ParserProofs.Runtime.SequenceTerminalRewrite.run
def run (input : Input) : Result :=
  let result := ParserProofs.SequenceTerminalRewrite.plan (operationOfCode input.operation) {
    sequenceReceiver := input.sequenceReceiver == 1
    arrayReceiver := input.arrayReceiver == 1
    rangeReceiver := input.rangeReceiver == 1
    ulongRangeReceiver := input.ulongRangeReceiver == 1
    charRangeReceiver := input.charRangeReceiver == 1
  }
  {
    plan := actionCode result.action |||
      ((if result.trackList then 8 else 0) : UInt8) |||
      ((if result.trackRange then 16 else 0) : UInt8) |||
      ((if result.trackCharRange then 32 else 0) : UInt8)
  }

end ParserProofs.Runtime.SequenceTerminalRewrite
end
