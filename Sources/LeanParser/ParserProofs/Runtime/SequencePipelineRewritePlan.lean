import ParserProofs.SequenceAccumulationToTerminal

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

-- @describe scalar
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
