import ParserProofs.SnapshotLambdaSymbol

namespace ParserProofs.Runtime.SnapshotLambdaSymbolEncode

structure Input where
  ownerBits : UInt32
  slotBits : UInt64

structure Result where
  valid : Bool
  symbolBits : UInt32

def run (input : Input) : Result :=
  match SnapshotLambdaSymbol.encode input.ownerBits.toInt32.toInt input.slotBits.toInt64.toInt with
  | some symbol => ⟨true, (Int32.ofInt symbol).toUInt32⟩
  | none => ⟨false, 0⟩

end ParserProofs.Runtime.SnapshotLambdaSymbolEncode
