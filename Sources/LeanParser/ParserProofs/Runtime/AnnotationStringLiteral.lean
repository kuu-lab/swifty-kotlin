import ParserProofs.AnnotationStringLiteral

/-!
Word binding for annotation string literal delimiter stripping (KUU-4979).
Input: literal bytes plus a provenance flag (0 = canonical, 1 = legacy
annotation tokens). Output words: `[found, isRaw, start, stop]`; when `found`
is 0 the literal is malformed for its provenance.
-/

namespace ParserProofs.Runtime.AnnotationStringLiteral

open ParserProofs.AnnotationStringLiteral

structure ScanInput where
  bytes : ByteArray
  legacy : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match extract input.bytes.toList (input.legacy != 0) with
  | some extraction =>
    ⟨#[1, if extraction.isRaw then 1 else 0, UInt64.ofNat extraction.start, UInt64.ofNat extraction.stop]⟩
  | none => ⟨#[0, 0, 0, 0]⟩

end ParserProofs.Runtime.AnnotationStringLiteral
