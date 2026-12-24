import ParserProofs.Runtime.FrontendLexerRuntime

set_option warningAsError true

namespace ParserProofs.Tests.LexerByteScans

open ParserProofs.Runtime.LexerByteScans

def slice (count first second third fourth fifth : Nat) : SmallByteSlice :=
  ⟨count, first.toUInt8, second.toUInt8, third.toUInt8, fourth.toUInt8, fifth.toUInt8⟩

example : (scanUnicodeEscape (slice 4 117 48 48 52 49)).isNone = true := by decide

example : (scanUnicodeEscape (slice 5 117 48 48 71 49)).isNone = true := by decide

example :
    (scanUnicodeEscape (slice 5 117 68 56 48 48)).map (fun result => result.codeUnit.val) = some 55296 := by
  decide

example :
    (scanUnicodeEscape (slice 5 117 70 70 70 70)).map (fun result => result.codeUnit.val) = some 65535 := by
  decide

example :
    (scanUTF8Scalar (slice 3 226 130 172 0 0)).map
      (fun result => (result.scalar, result.width.byteCount)) = some (8364, 3) := by
  decide

example :
    (scanUTF8Scalar (slice 4 240 159 152 128 0)).map
      (fun result => (result.scalar, result.width.byteCount)) = some (128512, 4) := by
  decide

example : (scanUTF8Scalar (slice 3 237 160 128 0 0)).isNone = true := by decide

example : (scanUTF8Scalar (slice 3 224 128 128 0 0)).isNone = true := by decide

example : (scanUTF8Scalar (slice 3 226 130 40 0 0)).isNone = true := by decide

example : (scanUTF8Scalar (slice 4 244 144 128 128 0)).isNone = true := by decide

end ParserProofs.Tests.LexerByteScans

namespace ParserProofs.Tests.LexerByteScansScalar

open ParserProofs.Runtime.LexerByteScans

example (input : ParserProofs.Runtime.LexerUnicodeEscape.Input) :
    (ParserProofs.Runtime.LexerUnicodeEscape.run input).encoded.toNat =
      (scanUnicodeEscapeFrom input.count input.first input.second input.third input.fourth input.fifth).toNat := by
  apply Nat.mod_eq_of_lt
  unfold scanUnicodeEscapeFrom
  dsimp only
  split
  · decide
  · rename_i result _
    have bound := result.codeUnit.isLt
    change (result.codeUnit.val * 8 + 5) % (2 ^ 64) < 2 ^ 32
    omega

example (input : ParserProofs.Runtime.LexerUTF8Scalar.Input) :
    (ParserProofs.Runtime.LexerUTF8Scalar.run input).encoded.toNat =
      (scanUTF8ScalarFrom input.count input.first input.second input.third input.fourth input.fifth).toNat := by
  apply Nat.mod_eq_of_lt
  unfold scanUTF8ScalarFrom
  dsimp only
  split
  · decide
  · rename_i result _
    have scalarBound := result.scalarIsValid.1
    have widthBound := (utf8WidthIsOneThroughFour result.width).2
    change (result.scalar * 8 + result.width.byteCount) % (2 ^ 64) < 2 ^ 32
    omega

end ParserProofs.Tests.LexerByteScansScalar
