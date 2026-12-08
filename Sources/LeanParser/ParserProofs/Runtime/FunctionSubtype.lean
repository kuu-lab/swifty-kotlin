/-
Record-shaped function subtype acceptance for the generated word binding.
Input: structural flags (bit0 callableReferenceMismatch, bit1 countsEqual, bit2 suspendEqual,
bit3 nullabilityOk), returnCovariant, paramCount, then per-parameter contravariant bit.
-/
import ParserProofs.FunctionSubtype

namespace ParserProofs.Runtime.FunctionSubtype

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  accepted : UInt8
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let flags := wordAt words 0
  let bit (n : UInt64) := (flags / n) % 2 == 1
  let returnCovariant := wordAt words 1 != 0
  let paramCount := (wordAt words 2).toNat
  let valid := words.size == 3 + paramCount
  let params := (List.range paramCount).map fun index => wordAt words (3 + index) != 0
  let accepted := functionSubtypeAccepted
    (bit 1) (bit 2) (bit 4) (bit 8) params returnCovariant
  ⟨if accepted then 1 else 0, if valid then 1 else 0⟩

end ParserProofs.Runtime.FunctionSubtype
