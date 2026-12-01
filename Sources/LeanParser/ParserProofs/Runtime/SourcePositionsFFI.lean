import ParserProofs.SourcePositions

namespace ParserProofs.Runtime.SourcePositionsFFI

open ParserProofs.SourcePositions

@[extern "kswiftk_lean_source_read_line_start"]
opaque readLineStart (context index : USize) : USize

@[export kswiftk_lean_source_compute_line_starts]
def computeLineStarts (bytes : ByteArray) : Array Nat :=
  lineStarts bytes

@[export kswiftk_lean_source_compute_window]
def computeWindow (context count fileSize : USize) (coordinate character : Int) (byLine : Bool) : Window :=
  let start := fun index => (readLineStart context (USize.ofNat index)).toNat
  if byLine then windowAtLine start count.toNat fileSize.toNat coordinate character
  else prefixAtOffset start count.toNat fileSize.toNat coordinate

@[export kswiftk_lean_source_compute_column]
def computeColumn (text : String) (character : Int) (toUTF8 : Bool) : Nat :=
  if toUTF8 then utf8Column text.toList character.toNat
  else utf16Column text.toList

end ParserProofs.Runtime.SourcePositionsFFI
