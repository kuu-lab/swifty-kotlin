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
