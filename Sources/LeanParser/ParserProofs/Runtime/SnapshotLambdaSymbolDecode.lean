import ParserProofs.SnapshotLambdaSymbol

namespace ParserProofs.Runtime.SnapshotLambdaSymbolDecode

structure Input where
  symbolBits : UInt32

structure Result where
  valid : Bool
  owner : UInt32
  slot : UInt8

-- @describe word
def run (input : Input) : Result :=
  match SnapshotLambdaSymbol.decode input.symbolBits.toInt32.toInt with
  | some (owner, slot) => ⟨true, UInt32.ofNat owner.toNat, UInt8.ofNat slot.toNat⟩
  | none => ⟨false, 0, 0⟩

end ParserProofs.Runtime.SnapshotLambdaSymbolDecode
