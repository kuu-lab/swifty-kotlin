/-
Record-shaped klib IR index offset scan for the generated scan binding.
Input words are the chunk size, header size (max word for an incomplete header),
and the sizes as signed 64-bit words. The result begins with a status word.
-/
import ParserProofs.KlibIrIndex

namespace ParserProofs.Runtime.KlibIrIndex

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  if input.words.size < 2 then
    ⟨#[1, 0]⟩
  else
    let missingHeader : UInt64 := 18446744073709551615
    let chunkSize := input.words.getD 0 0
    let headerSize := input.words.getD 1 0
    let sizes := (input.words.toList.drop 2).map fun w => w.toInt64.toInt
    let header := if headerSize == missingHeader then none else some headerSize.toNat
    match ParserProofs.KlibIrIndex.offsets chunkSize.toNat header sizes with
    | .ok offsets =>
      ⟨([UInt64.ofNat 0] ++ offsets.map fun o => o.toUInt64).toArray⟩
    | .error (.invalidSize size) =>
      ⟨#[1, size.toInt64.toUInt64]⟩
    | .error .incompleteSizeHeader =>
      ⟨#[2]⟩
    | .error .truncatedPayload =>
      ⟨#[3]⟩

end ParserProofs.Runtime.KlibIrIndex
