import ParserProofs.SequenceAsSequenceDecision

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

-- @describe scalar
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
