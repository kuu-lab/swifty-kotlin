/-
Record-shaped max-stack site requirement for the generated word binding.
Input: base, count, then per-element width.
-/
import BackendProofs.JVMFramePlans

namespace ParserProofs.Runtime.MaxStackBound

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  requirement : UInt64
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let base := (wordAt words 0).toNat
  let count := (wordAt words 1).toNat
  let valid := words.size == 2 + count
  let widths := (List.range count).map fun index => (wordAt words (2 + index)).toNat
  ⟨UInt64.ofNat (siteRequirement base widths), if valid then 1 else 0⟩

end ParserProofs.Runtime.MaxStackBound
