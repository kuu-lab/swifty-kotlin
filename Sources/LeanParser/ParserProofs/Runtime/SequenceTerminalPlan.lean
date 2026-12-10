import ParserProofs.SequenceTerminalPlan

namespace ParserProofs.Runtime.SequenceTerminalPlan

structure Input where
  names : ByteArray
  hasResolvedSymbol : UInt64
  isFunctionSymbol : UInt64
  sourceBackedSymbol : UInt64
  hasReceiver : UInt64
  receiverKind : UInt64
  argumentCount : UInt64

structure Result where
  words : Array UInt64

private def boolOf (value : UInt64) : Bool := value != 0

private def receiverOf (kind : UInt64) : ParserProofs.SequenceTerminalPlan.ReceiverRepresentation :=
  if kind == 1 then .runtimeBox
  else if kind == 2 then .sourceObject
  else if kind == 0 then .notSequence
  else .unknown

-- @describe word
def run (input : Input) : Result :=
  let semantic : ParserProofs.SequenceTerminalPlan.Input := {
    names := input.names.data.toList
    hasResolvedSymbol := boolOf input.hasResolvedSymbol
    isFunctionSymbol := boolOf input.isFunctionSymbol
    sourceBackedSymbol := boolOf input.sourceBackedSymbol
    hasReceiver := boolOf input.hasReceiver
    receiver := receiverOf input.receiverKind
    argumentCount := input.argumentCount.toNat
  }
  ⟨ParserProofs.SequenceTerminalPlan.encodeDecision semantic⟩

end ParserProofs.Runtime.SequenceTerminalPlan
