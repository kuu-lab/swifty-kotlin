/-
Record-shaped DEFLATE Huffman table construction for the generated scan binding.
Input: code lengths as words (bit-pattern of signed Int64s). Output: trailing
array of cells — error case yields a single-element array, matching the
hand-written binding exactly.
-/
import ParserProofs.DeflateHuffman

namespace ParserProofs.Runtime.DeflateHuffman

structure Input where
  words : Array UInt64

structure Result where
  cells : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  match DeflateHuffman.build (input.words.toList.map (·.toInt64.toInt)) with
  | .error length => ⟨#[length.toInt64.toUInt64]⟩
  | .ok table =>
    ⟨(#[table.maxLength, table.prefixLength] ++ table.counts ++ table.symbols ++ table.prefixes).map Nat.toUInt64⟩

end ParserProofs.Runtime.DeflateHuffman
