import ParserProofs.DeflateHuffmanDecode

namespace ParserProofs.Runtime.DeflateHuffmanDecodeFFI

-- Bits 0–1 hold the tag, bits 2–5 the consumed width, and bits 6 and up the symbol index.
@[export kswiftk_lean_deflate_huffman_decode_compute]
def compute (counts : Array Nat) (word : UInt64) (available maxLength : UInt8) : UInt64 :=
  match DeflateHuffmanDecode.scan counts word.toNat available.toNat maxLength.toNat with
  | .symbol index width => index.toUInt64 * 64 + width.toUInt64 * 4
  | .empty => 1
  | .noMatch width => width.toUInt64 * 4 + 2
  | .truncated width => width.toUInt64 * 4 + 3

end ParserProofs.Runtime.DeflateHuffmanDecodeFFI
