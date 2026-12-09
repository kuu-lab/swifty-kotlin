/-
Record-shaped when-coverage exhaustiveness decision for the generated scan binding.
Input layout: [candidateCount, candidates..., coveredCount, covered...]
(self-delimiting sections) with hasElse as a fixed parameter.
-/
import ParserProofs.WhenCoverage

namespace ParserProofs.Runtime.WhenCoverage

structure Input where
  words : Array UInt64
  hasElse : UInt64

structure Result where
  exhaustive : UInt64

private def decodeSections (words : Array UInt64) : List Nat × List Nat :=
  if words.size < 1 then ([], []) else
  let candidateCount := words[0]!.toNat
  let candidates := (words.extract 1 (1 + candidateCount)).toList.map (·.toNat)
  let coveredStart := 1 + candidateCount
  if words.size < coveredStart + 1 then (candidates, []) else
  let coveredCount := words[coveredStart]!.toNat
  let covered := (words.extract (coveredStart + 1) (coveredStart + 1 + coveredCount)).toList.map (·.toNat)
  (candidates, covered)

-- @describe word
def run (input : Input) : Result :=
  let (candidates, covered) := decodeSections input.words
  ⟨if WhenCoverage.isExhaustive (input.hasElse != 0) candidates covered then 1 else 0⟩

end ParserProofs.Runtime.WhenCoverage
