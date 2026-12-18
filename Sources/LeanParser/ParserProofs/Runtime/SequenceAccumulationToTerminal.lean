import ParserProofs.SequenceAccumulationToTerminal

set_option warningAsError true

-- Sections preserve the source modules' local opens.

section
namespace ParserProofs.Runtime.SequenceAccumulationRewritePlan

structure ScalarInput where
  operationCode : UInt8
  isTrackedRuntimeSequence : Bool
  argumentCount : UInt8

structure ScalarResult where
  operation : Option ParserProofs.SequenceAccumulationRewritePlan.Operation
  closureEnvironment : ParserProofs.SequenceAccumulationRewritePlan.ClosureEnvironment

-- @describe scalar ParserProofs.Runtime.SequenceAccumulationRewritePlan.run
def run (input : ScalarInput) : ScalarResult :=
  match ParserProofs.SequenceAccumulationRewritePlan.select
    input.isTrackedRuntimeSequence input.operationCode input.argumentCount.toNat with
  | none => ⟨none, .synthesizeZero⟩
  | some plan => ⟨some plan.operation, plan.closureEnvironment⟩

end ParserProofs.Runtime.SequenceAccumulationRewritePlan
end

section
namespace ParserProofs.Runtime.SequencePipelineRewritePlan

structure Input where
  symbolOperationCode : UInt8
  calleeOperationCode : UInt8
  hasSymbol : Bool
  sourceBacked : Bool
  runtimeBox : Bool
  receiverIsArray : Bool
  argumentCount : UInt8
  lambdaHasCapture : Bool
  hasThrownResult : Bool

structure Result where
  operation : Option ParserProofs.SequencePipelineRewrite.Operation
  useRuntimeBridge : Bool
  lambdaContext : ParserProofs.SequencePipelineRewrite.LambdaContext
  forwardThrownResult : Bool

-- @describe scalar ParserProofs.Runtime.SequencePipelineRewritePlan.run
def run (input : Input) : Result :=
  let decision := ParserProofs.SequencePipelineRewrite.plan {
    symbolOperation := input.symbolOperationCode
    calleeOperation := input.calleeOperationCode
    hasSymbol := input.hasSymbol
    sourceBacked := input.sourceBacked
    runtimeBox := input.runtimeBox
    receiverIsArray := input.receiverIsArray
    argumentCount := input.argumentCount
    lambdaHasCapture := input.lambdaHasCapture
    hasThrownResult := input.hasThrownResult
  }
  {
    operation := decision.operation
    useRuntimeBridge := decision.useRuntimeBridge
    lambdaContext := decision.lambdaContext
    forwardThrownResult := decision.forwardThrownResult
  }

end ParserProofs.Runtime.SequencePipelineRewritePlan
end

section
namespace ParserProofs.Runtime.SequenceTerminalRewrite

open ParserProofs.SequenceTerminalRewrite

structure Input where
  operation : UInt8
  sequenceReceiver : Bool
  arrayReceiver : Bool
  rangeReceiver : Bool
  ulongRangeReceiver : Bool
  charRangeReceiver : Bool
  deriving DecidableEq

structure Result where
  action : ParserProofs.SequenceTerminalRewrite.Action
  trackList : Bool
  trackRange : Bool
  trackCharRange : Bool
  deriving DecidableEq

def operationOfCode (code : UInt8) : Operation :=
  match code with
  | 1 => .toList
  | 2 => .reversed
  | 3 => .asReversed
  | _ => .unknown

-- @describe scalar ParserProofs.Runtime.SequenceTerminalRewrite.run
def run (input : Input) : Result :=
  let result := ParserProofs.SequenceTerminalRewrite.plan (operationOfCode input.operation) {
    sequenceReceiver := input.sequenceReceiver
    arrayReceiver := input.arrayReceiver
    rangeReceiver := input.rangeReceiver
    ulongRangeReceiver := input.ulongRangeReceiver
    charRangeReceiver := input.charRangeReceiver
  }
  {
    action := result.action
    trackList := result.trackList
    trackRange := result.trackRange
    trackCharRange := result.trackCharRange
  }

end ParserProofs.Runtime.SequenceTerminalRewrite
end
