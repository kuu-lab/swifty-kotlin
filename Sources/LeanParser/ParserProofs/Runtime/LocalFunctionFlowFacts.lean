import ParserProofs.LocalFunctionFlowFacts

namespace ParserProofs.Runtime.LocalFunctionFlowFacts

open ParserProofs.LocalFunctionFlowFacts

structure ScanInput where
  words : Array UInt64
  factCount : UInt64

structure ScanResult where
  inherited : Array UInt64

private def decodeRoot (kind : UInt64) (flag : Bool) : Option Root :=
  match kind with
  | 0 => some (.mutableLocal flag)
  | 1 => some (.immutableLocal flag)
  | 2 => some (.property flag)
  | 3 => some .receiver
  | 4 => some .unsupported
  | _ => none

/-
Each row contains fact stability, root kind, root flag, property count, and one stability
word per property. A malformed row yields an empty plan.
-/
-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let count := input.factCount.toNat
  let words := input.words
  if count > words.size / 4 then return ⟨#[]⟩
  let mut result : Array UInt64 := #[]
  let mut offset := 0
  for _ in [0:count] do
    if offset + 4 > words.size then return ⟨#[]⟩
    let factStable := words.getD offset 0 == 1
    let some root := decodeRoot (words.getD (offset + 1) 0) (words.getD (offset + 2) 0 == 1)
      | return ⟨#[]⟩
    let start := offset + 4
    let stop := start + (words.getD (offset + 3) 0).toNat
    if stop > words.size then return ⟨#[]⟩
    let properties := (words.extract start stop).toList.map (· == 1)
    result := result.push (if inherits factStable root properties then 1 else 0)
    offset := stop
  return ⟨if offset == words.size then result else #[]⟩

end ParserProofs.Runtime.LocalFunctionFlowFacts
