import ParserProofs.SequenceAsSequenceDecision

namespace ParserProofs.Runtime.SequenceAsSequenceDecision

open ParserProofs

structure SequenceAsSequenceDecisionInput where
  flags : UInt64
  argumentCount : UInt8
  receiverStaticKind : UInt8

structure SequenceAsSequenceDecisionResult where
  action : UInt8
  trackReceiverStaticKind : UInt8
  trackSequenceResult : UInt8

private def flag (flags : UInt64) (bit : UInt64) : Bool :=
  flags &&& (1 <<< bit) != 0

private def staticKind (tag : UInt8) : SequenceAsSequenceStaticKind :=
  if tag == 1 then .list
  else if tag == 2 then .set
  else if tag == 3 then .map
  else if tag == 4 then .array
  else if tag == 5 then .sequence
  else if tag == 6 then .string
  else .unknown

private def inputOf (request : SequenceAsSequenceDecisionInput) : SequenceAsSequenceInput := {
  isAsSequence := flag request.flags 0
  argumentCount := request.argumentCount.toNat
  receiverHasTrackedClassification := flag request.flags 1
  receiverArrayTracked := flag request.flags 2
  receiverListTracked := flag request.flags 3
  receiverStaticKind := staticKind request.receiverStaticKind
  sourceBackedSymbol := flag request.flags 4
  receiverRuntimeBox := flag request.flags 5
  symbolResolved := flag request.flags 6
  externalLinkNameIsEmpty := flag request.flags 7
  resultExists := flag request.flags 8
}

private def actionTag : SequenceAsSequenceAction → UInt8
  | .notApplicable => 0
  | .deferToSource => 1
  | .arrayBridge => 2
  | .listBridge => 3
  | .preserveUnboundCall => 4
  | .preserveResolvedCall => 5
  | .preserveResolvedUnlinkedCall => 6

private def boolTag (value : Bool) : UInt8 := if value then 1 else 0

-- @describe scalar
def run (request : SequenceAsSequenceDecisionInput) : SequenceAsSequenceDecisionResult :=
  let input := inputOf request
  {
    action := actionTag (sequenceAsSequenceAction input)
    trackReceiverStaticKind := boolTag (shouldTrackAsSequenceReceiverStaticKind input)
    trackSequenceResult := boolTag (shouldTrackSequenceAsSequenceResult input)
  }

end ParserProofs.Runtime.SequenceAsSequenceDecision
