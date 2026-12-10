import ParserProofs.SequenceFlatMapPlan

namespace ParserProofs.Runtime.SequenceFlatMapPlan

structure SequenceFlatMapInput where
  operation : UInt8
  callbackForm : UInt8
  receiverIsSequence : UInt8
  receiverIsArray : UInt8
  isSequenceStdlibFunction : UInt8

structure SequenceFlatMapResult where
  action : UInt8
  resultIsSequence : UInt8

private def boolOf (tag : UInt8) : Bool := tag != 0

private def actionTag : ParserProofs.SequenceFlatMapPlan.Action → UInt8
  | .preserve => 0
  | .unpackPackedFunctionValue => 1
  | .useExpandedCalleeEnvironment => 2

-- @describe scalar
def run (input : SequenceFlatMapInput) : SequenceFlatMapResult :=
  let semantic : ParserProofs.SequenceFlatMapPlan.Input := {
    operation := input.operation
    callbackForm := input.callbackForm
    receiverIsSequence := boolOf input.receiverIsSequence
    receiverIsArray := boolOf input.receiverIsArray
    isSequenceStdlibFunction := boolOf input.isSequenceStdlibFunction
  }
  let action := ParserProofs.SequenceFlatMapPlan.action semantic
  {
    action := actionTag action
    resultIsSequence := if ParserProofs.SequenceFlatMapPlan.propagatesSequenceResult semantic then 1 else 0
  }

end ParserProofs.Runtime.SequenceFlatMapPlan
