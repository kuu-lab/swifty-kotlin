/-
Record-shaped KLIB binary lattice and coordinate decoding for the generated word binding.
-/
import ParserProofs.KlibBinaryEncoding

namespace ParserProofs.Runtime.KlibBinaryEncoding

structure Input where
  code : UInt64
  usesZigZag : UInt8

structure Result where
  first : UInt64
  second : UInt64
  start : UInt64
  finish : UInt64
  projectionIsStar : UInt64
  projectionOrdinal : UInt64
  projectionTypeIndex : UInt64

-- @describe word
def run (input : Input) : Result :=
  let decoded := ParserProofs.KlibBinaryEncoding.decodeLattice input.code
  let coordinates := ParserProofs.KlibBinaryEncoding.decodeCoordinates input.code (input.usesZigZag != 0)
  let projection := ParserProofs.KlibBinaryEncoding.decodeTypeProjection input.code
  ⟨decoded.first.toUInt64, decoded.second.toUInt64, coordinates.start.toUInt64, coordinates.finish.toUInt64,
    if projection.isStar then 1 else 0, projection.varianceOrdinal.toUInt64, projection.typeIndex.toUInt64⟩

end ParserProofs.Runtime.KlibBinaryEncoding
