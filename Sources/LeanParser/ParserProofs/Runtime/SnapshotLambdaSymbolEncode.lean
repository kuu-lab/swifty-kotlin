import ParserProofs.SnapshotLambdaSymbol

namespace ParserProofs.Runtime.SnapshotLambdaSymbolEncode

structure Input where
  ownerBits : UInt32
  slotBits : UInt64

structure Result where
  valid : Bool
  symbolBits : UInt32

-- @describe word
def run (input : Input) : Result :=
  let owner := input.ownerBits.toInt32.toInt
  let slot := input.slotBits.toInt64.toInt
  match SnapshotLambdaSymbol.encode owner slot with
  | some symbol => ⟨true, (Int32.ofInt symbol).toUInt32⟩
  | none => ⟨false, (Int32.ofInt (SnapshotLambdaSymbol.encodeLive owner slot)).toUInt32⟩

end ParserProofs.Runtime.SnapshotLambdaSymbolEncode
