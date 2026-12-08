/-
Record-shaped closure write preservation verdict for the generated word binding.
Input: count, then per-write flags (bit0 deferred, 1 hasValue, 2 capturesEmpty, 3 typeOk, 4 subtypeOk).
-/
import ParserProofs.ClosureWritesPreserve

namespace ParserProofs.Runtime.ClosureWritesPreserve

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  preserve : UInt8
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let writes := (List.range count).map fun index =>
    let flags := wordAt words (1 + index)
    (⟨flags % 2 == 1, (flags / 2) % 2 == 1, (flags / 4) % 2 == 1,
      (flags / 8) % 2 == 1, (flags / 16) % 2 == 1⟩ : WriteEvidence)
  ⟨if closureWritesPreserve writes then 1 else 0, if valid then 1 else 0⟩

end ParserProofs.Runtime.ClosureWritesPreserve
