import ParserProofs.SequenceCallPlans

set_option warningAsError true

section

/- Original module: SequenceAccumulationToTerminal. -/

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

end

section

/- Original module: SequenceAsSequenceDecision. -/

namespace ParserProofs.Runtime.SequenceAsSequenceDecision

open ParserProofs

structure SequenceAsSequenceDecisionInput where
  isAsSequence : Bool
  argumentCount : UInt8
  receiverHasTrackedClassification : Bool
  receiverArrayTracked : Bool
  receiverListTracked : Bool
  receiverStaticKind : SequenceAsSequenceStaticKind
  sourceBackedSymbol : Bool
  receiverRuntimeBox : Bool
  symbolResolved : Bool
  externalLinkNameIsEmpty : Bool
  resultExists : Bool

structure SequenceAsSequenceDecisionResult where
  action : SequenceAsSequenceAction
  trackReceiverStaticKind : Bool
  trackSequenceResult : Bool

-- @describe scalar ParserProofs.Runtime.SequenceAsSequenceDecision.run
def run (request : SequenceAsSequenceDecisionInput) : SequenceAsSequenceDecisionResult :=
  let input : SequenceAsSequenceInput := {
    isAsSequence := request.isAsSequence
    argumentCount := request.argumentCount.toNat
    receiverHasTrackedClassification := request.receiverHasTrackedClassification
    receiverArrayTracked := request.receiverArrayTracked
    receiverListTracked := request.receiverListTracked
    receiverStaticKind := request.receiverStaticKind
    sourceBackedSymbol := request.sourceBackedSymbol
    receiverRuntimeBox := request.receiverRuntimeBox
    symbolResolved := request.symbolResolved
    externalLinkNameIsEmpty := request.externalLinkNameIsEmpty
    resultExists := request.resultExists
  }
  {
    action := sequenceAsSequenceAction input
    trackReceiverStaticKind := shouldTrackAsSequenceReceiverStaticKind input
    trackSequenceResult := shouldTrackSequenceAsSequenceResult input
  }

end ParserProofs.Runtime.SequenceAsSequenceDecision

end

section

/- Original module: WindowedTransformBridgePlan. -/

namespace ParserProofs.Runtime.WindowedTransformBridgePlan

structure Input where
  callableFlags : Array UInt64

structure Result where
  valid : UInt8
  callableIndex : UInt64
  stepArgumentIndex : UInt64
  partialWindowsArgumentIndex : UInt64
  closureArgumentIndex : UInt64

private def encodeIndex : Option Nat → UInt64
  | none => UInt64.ofNat 18446744073709551615
  | some index => UInt64.ofNat index

-- @describe word ParserProofs.Runtime.WindowedTransformBridgePlan.run
def run (input : Input) : Result :=
  let callableFlags := input.callableFlags.map fun flag => flag != 0
  match ParserProofs.planWindowedTransformBridge callableFlags with
  | none => ⟨0, 0, UInt64.ofNat 18446744073709551615, UInt64.ofNat 18446744073709551615, UInt64.ofNat 18446744073709551615⟩
  | some plan =>
      ⟨1, UInt64.ofNat plan.callableIndex,
        encodeIndex plan.stepArgumentIndex,
        encodeIndex plan.partialWindowsArgumentIndex,
        encodeIndex plan.closureArgumentIndex⟩

end ParserProofs.Runtime.WindowedTransformBridgePlan

end
