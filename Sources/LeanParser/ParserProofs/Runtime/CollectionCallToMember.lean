import ParserProofs.CollectionCallToMember

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.CollectionCallPropagation

open ParserProofs.CollectionCallPropagation

structure Input where
  operation : UInt8
  listReceiver : UInt8
  mapReceiver : UInt8
  rangeReceiver : UInt8

structure Output where
  addList : UInt8
  addMap : UInt8

-- @describe scalar ParserProofs.Runtime.CollectionCallPropagation.run
def run (input : Input) : Output :=
  let result := propagate (Operation.ofCode input.operation)
    (input.listReceiver != 0) (input.mapReceiver != 0) (input.rangeReceiver != 0)
  { addList := if result.addList then 1 else 0
    addMap := if result.addMap then 1 else 0 }

end ParserProofs.Runtime.CollectionCallPropagation
end

section
namespace ParserProofs.Runtime.CollectionHOFRewrite

open ParserProofs.CollectionHOFRewritePlan

structure Input where
  operation : UInt8
  argumentCount : UInt8
  receiverIsTrackedList : UInt8
  otherIsGenericKotlinArray : UInt8
  hasResult : UInt8
  canThrow : UInt8
  hasThrownResult : UInt8

structure Result where
  rewriteCode : UInt8
  otherArgumentIndex : UInt8
  transformArgumentIndex : UInt8
  environmentArgumentIndex : UInt8
  bridgeCanThrow : UInt8
  forwardThrownResult : UInt8
  resultActions : UInt8

-- @describe scalar ParserProofs.Runtime.CollectionHOFRewrite.run
def run (input : Input) : Result :=
  let result := ParserProofs.CollectionHOFRewritePlan.run {
    operation := input.operation
    argumentCount := input.argumentCount
    receiverIsTrackedList := input.receiverIsTrackedList
    otherIsGenericKotlinArray := input.otherIsGenericKotlinArray
    hasResult := input.hasResult
    canThrow := input.canThrow
    hasThrownResult := input.hasThrownResult
  }
  {
    rewriteCode := result.rewriteCode
    otherArgumentIndex := result.otherArgumentIndex
    transformArgumentIndex := result.transformArgumentIndex
    environmentArgumentIndex := result.environmentArgumentIndex
    bridgeCanThrow := result.bridgeCanThrow
    forwardThrownResult := result.forwardThrownResult
    resultActions := result.resultActions
  }

end ParserProofs.Runtime.CollectionHOFRewrite
end

section
namespace ParserProofs.Runtime.CollectionMemberRewrite

-- @describe word ParserProofs.Runtime.CollectionMemberRewrite.run
def run (input : ParserProofs.CollectionMemberRewrite.Input) : ParserProofs.CollectionMemberRewrite.Plan :=
  ParserProofs.CollectionMemberRewrite.run input

end ParserProofs.Runtime.CollectionMemberRewrite
end
