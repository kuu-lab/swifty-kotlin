/-
Record-shaped runtime variant selection for the generated scan binding.
Variants arrive as flat 5-words-per-variant records
(category, usage, platform, environment, elements).
-/
import ParserProofs.RuntimeVariant

namespace ParserProofs.Runtime.RuntimeVariant

open ParserProofs.RuntimeVariant

structure Input where
  words : Array UInt64

structure Result where
  status : UInt64
  position : UInt64

private def decodeVariants (words : Array UInt64) : Array RVVariant :=
  let count := words.size / 5
  (List.range count).toArray.map fun index =>
    let base := index * 5
    ({ category := words[base]!.toNat
       usage := words[base + 1]!.toNat
       platform := words[base + 2]!.toNat
       environment := words[base + 3]!.toNat
       elements := words[base + 4]!.toNat } : RVVariant)

-- @describe word
def run (input : Input) : Result :=
  match rvSelect (decodeVariants input.words) with
  | none => ⟨0, 0⟩
  | some position => ⟨1, position.toUInt64⟩

end ParserProofs.Runtime.RuntimeVariant
