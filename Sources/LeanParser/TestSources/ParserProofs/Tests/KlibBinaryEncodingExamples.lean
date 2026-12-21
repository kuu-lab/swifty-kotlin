import ParserProofs.KlibBinary

namespace ParserProofs.Tests.KlibBinaryEncodingExamples

open ParserProofs.KlibBinaryEncoding

example : decodeLattice 0 = ⟨0, 0⟩ := by decide
example : decodeLattice 1 = ⟨1, 0⟩ := by decide
example : decodeLattice 2 = ⟨0, 1⟩ := by decide
example : decodeLattice 0xFFFFFFFFFFFFFFFF = ⟨0xFFFFFFFF, 0xFFFFFFFF⟩ := by decide
example : decodeCoordinates 0 false = ⟨0, 0⟩ := by decide
example : zigzagDecode32 0 = 0 := by decide
example : zigzagDecode32 1 = 0xFFFFFFFF := by decide
example : zigzagDecode32 2 = 1 := by decide
example : zigzagDecode32 3 = 0xFFFFFFFE := by decide


example : decodeTypeProjection 0 = ⟨true, 2, 0⟩ := by decide
example : decodeTypeProjection 1 = ⟨false, 0, 0⟩ := by decide
example : decodeTypeProjection 2 = ⟨false, 1, 0⟩ := by decide
example : decodeTypeProjection 3 = ⟨false, 2, 0⟩ := by decide
example : decodeTypeProjection 4 = ⟨false, 2, 1⟩ := by decide
example : decodeTypeProjection 8 = ⟨false, 2, 2⟩ := by decide
example : decodeTypeProjection 21 = ⟨false, 0, 5⟩ := by decide
example : decodeTypeProjection 22 = ⟨false, 1, 5⟩ := by decide
example : decodeTypeProjection 23 = ⟨false, 2, 5⟩ := by decide
example : decodeTypeProjection 0xFFFFFFFFFFFFFFFF = ⟨false, 2, 0xFFFFFFFF⟩ := by decide
example : decodeTypeProjection 0x8000000000000000 = ⟨false, 2, 0⟩ := by decide
example : decodeTypeProjection 0x8000000000000003 = ⟨false, 2, 0⟩ := by decide

end ParserProofs.Tests.KlibBinaryEncodingExamples
