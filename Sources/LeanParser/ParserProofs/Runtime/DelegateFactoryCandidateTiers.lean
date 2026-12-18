import ParserProofs.DelegateFactoryCandidateTiers

namespace ParserProofs.Runtime.DelegateFactoryCandidateTiers

open ParserProofs.DelegateFactoryCandidateTiers

structure ScanInput where
  words : Array UInt64
  hasExplicitReceiver : Bool

structure ScanResult where
  valid : Bool
  tiers : Array UInt64

private def readTier (words : Array UInt64) (offset : Nat) : Option (Tier × Nat) := do
  let count ← words[offset]?
  let start := offset + 1
  let endOffset := start + count.toNat
  if endOffset > words.size then none
  else some ((words.extract start endOffset).toList, endOffset)

-- Each tier starts with its length. The four fixed sources precede the implicit receiver tiers.
private def readCandidates (words : Array UInt64) : Option VisibleCandidates := do
  let (localFactories, afterLocal) ← readTier words 0
  let (receiver, afterReceiver) ← readTier words afterLocal
  let (scope, afterScope) ← readTier words afterReceiver
  let (constructors, afterConstructors) ← readTier words afterScope
  let mut offset := afterConstructors
  let mut implicitReceivers : List Tier := []
  while offset < words.size do
    let (tier, next) ← readTier words offset
    implicitReceivers := tier :: implicitReceivers
    offset := next
  return ⟨localFactories, receiver, implicitReceivers.reverse, scope, constructors⟩

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match readCandidates input.words with
  | none => ⟨false, #[]⟩
  | some candidates =>
    let tiers := select candidates input.hasExplicitReceiver
    ⟨true, tiers.toArray.foldl (fun words tier =>
      (words.push (UInt64.ofNat tier.length)) ++ tier.toArray) #[]⟩

end ParserProofs.Runtime.DelegateFactoryCandidateTiers
