import ParserProofs.SequenceAccumulationToTerminal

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

-- @describe scalar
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
