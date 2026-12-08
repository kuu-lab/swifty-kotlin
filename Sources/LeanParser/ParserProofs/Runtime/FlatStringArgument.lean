/-
Record-shaped flat string argument expansion for the generated word binding.
Input: count, then per-argument isString flag. Output: slot count, then
per-slot [width, array, field] triples.
-/
import ParserProofs.FlatStringArgument

namespace ParserProofs.Runtime.FlatStringArgument

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  output : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def encodeSlot : FlatSlot → List UInt64
  | .single a => [1, UInt64.ofNat a, 0]
  | .field a f => [4, UInt64.ofNat a, UInt64.ofNat f]

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let isString := (List.range count).map fun index => wordAt words (1 + index) != 0
  let plan := expandArguments isString
  let encoded := plan.flatMap encodeSlot
  ⟨if valid then 1 else 0, ([UInt64.ofNat plan.length] ++ encoded).toArray⟩

end ParserProofs.Runtime.FlatStringArgument
