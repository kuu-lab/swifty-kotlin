/-
Record-shaped Kotlin metadata UTF-16 chunk decoder for the generated scan binding.
Input words are the UTF-16 units; firstChunkNonempty and limit are fixed
parameters. Output: status (1 success / 0 decode failure) fixed with the
decoded bytes in the trailing array.
-/
import ParserProofs.KotlinMetadata

namespace ParserProofs.Runtime.KotlinMetadata

structure Input where
  words : Array UInt64
  firstChunkNonempty : UInt64
  limit : UInt64

structure Result where
  status : UInt64
  bytes : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let units := input.words.toList.map (·.toNat)
  match ParserProofs.KotlinMetadata.decode (input.firstChunkNonempty != 0) units input.limit.toNat with
  | some bytes => ⟨1, bytes.toArray.map UInt8.toUInt64⟩
  | none => ⟨0, #[]⟩

end ParserProofs.Runtime.KotlinMetadata
