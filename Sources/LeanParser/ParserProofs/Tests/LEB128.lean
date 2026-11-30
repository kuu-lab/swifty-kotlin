import ParserProofs.LEB128

namespace ParserProofs.LEB128

example : encodeUnsigned 0 = [0] := by native_decide
example : encodeUnsigned 127 = [127] := by native_decide
example : encodeUnsigned 128 = [128, 1] := by native_decide
example : encodeUnsigned 16383 = [255, 127] := by native_decide
example : encodeUnsigned 16384 = [128, 128, 1] := by native_decide
example : encodeUnsigned (2^64 - 1) = [255, 255, 255, 255, 255, 255, 255, 255, 255, 1] := by native_decide

example : encodeSigned 0 = [0] := by native_decide
example : encodeSigned (-1) = [127] := by native_decide
example : encodeSigned 63 = [63] := by native_decide
example : encodeSigned 64 = [192, 0] := by native_decide
example : encodeSigned (-64) = [64] := by native_decide
example : encodeSigned (-65) = [191, 127] := by native_decide
example : encodeSigned 127 = [255, 0] := by native_decide
example : encodeSigned 128 = [128, 1] := by native_decide
example : encodeSigned (-128) = [128, 127] := by native_decide
example : encodeSigned (-129) = [255, 126] := by native_decide
example : encodeSigned (2^63 - 1) = [255, 255, 255, 255, 255, 255, 255, 255, 255, 0] := by native_decide
example : encodeSigned (-(2^63)) = [128, 128, 128, 128, 128, 128, 128, 128, 128, 127] := by native_decide

example (n : Nat) (small : n < 2^64) : (encodeUnsigned n).length ≤ 10 :=
  encodeUnsigned_uint64_length_le_ten n small

example (n : Int) (lower : -(2^63) ≤ n) (upper : n < 2^63) : (encodeSigned n).length ≤ 10 :=
  encodeSigned_int64_length_le_ten n lower upper

end ParserProofs.LEB128
