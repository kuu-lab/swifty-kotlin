set_option warningAsError true

namespace ParserProofs.KlibBinaryEncoding

def decodeHalf (code : UInt64) : UInt32 :=
  let x0 := code &&& 0x5555555555555555
  let x1 := (x0 ^^^ (x0 >>> 1)) &&& 0x3333333333333333
  let x2 := (x1 ^^^ (x1 >>> 2)) &&& 0x0F0F0F0F0F0F0F0F
  let x3 := (x2 ^^^ (x2 >>> 4)) &&& 0x00FF00FF00FF00FF
  let x4 := (x3 ^^^ (x3 >>> 8)) &&& 0x0000FFFF0000FFFF
  let x5 := (x4 ^^^ (x4 >>> 16)) &&& 0x00000000FFFFFFFF
  x5.toUInt32

structure Lattice where
  first : UInt32
  second : UInt32
  deriving Repr, DecidableEq

def decodeLattice (code : UInt64) : Lattice :=
  ⟨decodeHalf code, decodeHalf (code >>> 1)⟩

def zigzagDecode32 (bits : UInt32) : UInt32 :=
  (bits >>> 1) ^^^ (0 - (bits &&& 1))

structure Coordinates where
  start : UInt32
  finish : UInt32
  deriving Repr, DecidableEq

def decodeCoordinates (code : UInt64) (usesZigZag : Bool) : Coordinates :=
  let decoded := decodeLattice code
  let start := if usesZigZag then zigzagDecode32 decoded.first else decoded.first
  ⟨start, start + decoded.second⟩

example : decodeLattice 0 = ⟨0, 0⟩ := by native_decide
example : decodeLattice 1 = ⟨1, 0⟩ := by native_decide
example : decodeLattice 2 = ⟨0, 1⟩ := by native_decide
example : decodeLattice 0xFFFFFFFFFFFFFFFF = ⟨0xFFFFFFFF, 0xFFFFFFFF⟩ := by native_decide
example : decodeCoordinates 0 false = ⟨0, 0⟩ := by native_decide
example : zigzagDecode32 0 = 0 := by native_decide
example : zigzagDecode32 1 = 0xFFFFFFFF := by native_decide
example : zigzagDecode32 2 = 1 := by native_decide
example : zigzagDecode32 3 = 0xFFFFFFFE := by native_decide

end ParserProofs.KlibBinaryEncoding
