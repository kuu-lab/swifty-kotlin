import ParserProofs.SnapshotLambdaToType

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.SnapshotLambdaSymbolDecode

structure Input where
  symbolBits : UInt32

structure Result where
  valid : Bool
  owner : UInt32
  slot : UInt8

-- @describe scalar ParserProofs.Runtime.SnapshotLambdaSymbolDecode.run
def run (input : Input) : Result :=
  match SnapshotLambdaSymbol.decode input.symbolBits.toInt32.toInt with
  | some (owner, slot) => ⟨true, UInt32.ofNat owner.toNat, UInt8.ofNat slot.toNat⟩
  | none => ⟨false, 0, 0⟩

end ParserProofs.Runtime.SnapshotLambdaSymbolDecode
end

section
namespace ParserProofs.Runtime.SnapshotLambdaSymbolEncode

structure Input where
  ownerBits : UInt32
  slotBits : UInt64

structure Result where
  valid : Bool
  symbolBits : UInt32

-- @describe scalar ParserProofs.Runtime.SnapshotLambdaSymbolEncode.run
def run (input : Input) : Result :=
  let owner := input.ownerBits.toInt32.toInt
  let slot := input.slotBits.toInt64.toInt
  match SnapshotLambdaSymbol.encode owner slot with
  | some symbol => ⟨true, (Int32.ofInt symbol).toUInt32⟩
  | none => ⟨false, (Int32.ofInt (SnapshotLambdaSymbol.encodeLive owner slot)).toUInt32⟩

end ParserProofs.Runtime.SnapshotLambdaSymbolEncode
end

section
namespace ParserProofs.Runtime.SnapshotTypeReference

open ParserProofs.SnapshotTypeReference

structure Input where
  discriminator : UInt8
  availableFields : UInt16
  captured : UInt8

structure Result where
  discriminator : UInt8

-- @describe scalar ParserProofs.Runtime.SnapshotTypeReference.run
@[inline] def run (input : Input) : Result :=
  let present := fun field : Field => (input.availableFields &&& field.bit) != 0
  match decision input.discriminator present (input.captured != 0) with
  | none => ⟨0⟩
  | some kind => ⟨kind.code⟩

end ParserProofs.Runtime.SnapshotTypeReference
end
