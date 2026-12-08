/-
Record-shaped suppression range verdict for the generated word binding.
Input layout: count, qfile, qstart, qend, qsev, then per entry file start end constraint.
-/
import ParserProofs.SuppressionRange

namespace ParserProofs.Runtime.SuppressionRange

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  suppressed : UInt8
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 5 + 4 * count
  let qfile := (wordAt words 1).toNat
  let qstart := (wordAt words 2).toNat
  let qend := (wordAt words 3).toNat
  let qsev := (wordAt words 4).toNat
  let entries := (List.range count).map fun index =>
    (⟨(wordAt words (5 + 4 * index)).toNat,
      (wordAt words (5 + 4 * index + 1)).toNat,
      (wordAt words (5 + 4 * index + 2)).toNat,
      (wordAt words (5 + 4 * index + 3)).toNat⟩ : SuppressionEntry)
  let verdict := if suppressionApplies entries qfile qstart qend qsev then 1 else 0
  ⟨verdict, if valid then 1 else 0⟩

end ParserProofs.Runtime.SuppressionRange
