import ParserProofs.DelegateConstraintRefinement

namespace ParserProofs.Runtime.DelegateConstraintRefinement

open ParserProofs.DelegateConstraintRefinement

structure ScanInput where
  words : Array UInt64
  variableCount : UInt64
  round : UInt64

structure ScanResult where
  actions : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let variableCount := input.variableCount.toNat
  let solved := (input.words.extract 0 variableCount).map (· == 1)
  let mut edges : Array Edge := #[]
  for i in [variableCount:input.words.size:2] do
    edges := edges.push ⟨(input.words[i]?.getD 0).toNat, (input.words[i + 1]?.getD 0).toNat⟩
  return ⟨(next solved edges input.round.toNat).map fun (edge, bound) =>
    UInt64.ofNat (2 * edge + match bound with | .lower => 0 | .upper => 1)⟩

end ParserProofs.Runtime.DelegateConstraintRefinement
