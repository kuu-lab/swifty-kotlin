import ParserProofs.DeflatePlans

set_option warningAsError true

namespace ParserProofs.Runtime.DeflateBackReferenceFFI

open ParserProofs.DeflateBackReference

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def tableWords (distance : Bool) : Array UInt64 :=
  let entries := if distance then (List.range 32).map distanceCode else (List.range 288).map lengthCode
  (entries.flatMap fun entry =>
    let code := entry.getD ⟨0, 0⟩
    [code.base.toUInt64, code.extraBitCount.toUInt64]).toArray

structure Input where
  distance : Bool

structure Result where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.DeflateBackReferenceFFI.run
def run (input : Input) : Result := ⟨tableWords input.distance⟩

/--
Legacy entry: write 288 length entries followed by 32 distance entries,
indexed by raw symbol. Each entry is [base, extraBitCount].
-/
@[export kswiftk_lean_deflate_back_reference_tables_compute]
def compute (context : USize) (_inputCount : UInt64) : IO UInt64 := do
  let words := tableWords false ++ tableWords true
  for index in [0:words.size] do
    writeOutput context index.toUInt64 (words.getD index 0)
  return words.size.toUInt64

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

structure Input where
  counts : List Nat
  word : UInt64
  available : UInt8
  maxLength : UInt8

structure Result where
  encoded : UInt64

-- @describe word ParserProofs.Runtime.DeflateHuffmanDecodeFFI.run
def run (input : Input) : Result :=
  let count := input.maxLength.toNat + 1
  if input.counts.length < count then ⟨0xffffffffffffffff⟩
  else ⟨compute (input.counts.take count).toArray input.word input.available input.maxLength⟩

end ParserProofs.Runtime.DeflateHuffmanDecodeFFI
