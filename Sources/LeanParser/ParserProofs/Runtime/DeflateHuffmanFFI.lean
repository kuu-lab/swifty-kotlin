import ParserProofs.DeflateHuffman

namespace ParserProofs.Runtime.DeflateHuffmanFFI

@[export kswiftk_lean_deflate_huffman_compute]
def compute (lengths : Array UInt64) : Array UInt64 :=
  match DeflateHuffman.build (lengths.toList.map (·.toInt64.toInt)) with
  | .error length => #[length.toInt64.toUInt64]
  | .ok table =>
    let cells := #[table.maxLength, table.prefixLength] ++ table.counts ++ table.symbols ++ table.prefixes
    cells.map Nat.toUInt64

end ParserProofs.Runtime.DeflateHuffmanFFI
