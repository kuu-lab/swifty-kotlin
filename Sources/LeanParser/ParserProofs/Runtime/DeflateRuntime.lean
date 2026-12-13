import ParserProofs.Deflate

set_option warningAsError true

namespace ParserProofs.Runtime.DeflateBackReferenceFFI

open ParserProofs.DeflateBackReference

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

/--
Write 288 length entries followed by 32 distance entries, indexed by raw symbol.
Each entry is `[base, extraBitCount]`. A zero base indicates an unused symbol.
-/
@[export kswiftk_lean_deflate_back_reference_tables_compute]
def compute (context : USize) (_inputCount : UInt64) : IO UInt64 := do
  let entries := (List.range 288).map lengthCode ++ (List.range 32).map distanceCode
  for (entry, index) in entries.zipIdx do
    let code := entry.getD ⟨0, 0⟩
    writeOutput context (UInt64.ofNat (2 * index)) (UInt64.ofNat code.base)
    writeOutput context (UInt64.ofNat (2 * index + 1)) (UInt64.ofNat code.extraBitCount)
  return UInt64.ofNat (2 * entries.length)

end ParserProofs.Runtime.DeflateBackReferenceFFI

/-
Record-shaped DEFLATE Huffman table construction for the generated scan binding.
Input: code lengths as words (bit-pattern of signed Int64s). Output: trailing
array of cells — error case yields a single-element array, matching the
hand-written binding exactly.
-/

namespace ParserProofs.Runtime.DeflateHuffman

structure Input where
  words : Array UInt64

structure Result where
  cells : Array UInt64

-- @describe word ParserProofs.Runtime.DeflateHuffman.run
def run (input : Input) : Result :=
  match DeflateHuffman.build (input.words.toList.map (·.toInt64.toInt)) with
  | .error length => ⟨#[length.toInt64.toUInt64]⟩
  | .ok table =>
    ⟨(#[table.maxLength, table.prefixLength] ++ table.counts ++ table.symbols ++ table.prefixes).map Nat.toUInt64⟩

end ParserProofs.Runtime.DeflateHuffman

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
