/-
Record-shaped labeled lambda binding verdict for the generated word binding.
Input: count, then per-token word (normal low-byte token code; 1001/1002 are
Swift feature-local codes for the increment and decrement operators).
-/
import ParserProofs.LabeledLambdaBinding

namespace ParserProofs.Runtime.LabeledLambdaBinding

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  binds : UInt8
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def decode (word : UInt64) : ParserProofs.LabeledLambdaBinding.Kind :=
  if word == 1001 || word == 1002 then .postfixSuffix
  else match word.toUInt8 with
    | 10 => .openBrace
    | 1 | 4 | 6 | 8 | 24 | 25 | 31 => .postfixSuffix
    | 11 => .closeBrace
    | _ => .other

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let tokens := (List.range count).map fun index => decode (wordAt words (1 + index))
  ⟨if ParserProofs.LabeledLambdaBinding.bindsToPostfix tokens then 1 else 0, if valid then 1 else 0⟩

end ParserProofs.Runtime.LabeledLambdaBinding
