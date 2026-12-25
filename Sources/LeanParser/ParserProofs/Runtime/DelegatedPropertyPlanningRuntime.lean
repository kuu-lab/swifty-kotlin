import ParserProofs.PropertyAccessAndDelegationPlans

namespace ParserProofs.Runtime.DelegateConstraintRefinement

open ParserProofs.DelegateConstraintRefinement

structure ScanInput where
  words : Array UInt64
  variableCount : UInt64
  round : UInt64

structure ScanResult where
  actions : Array UInt64

-- @describe word ParserProofs.Runtime.DelegateConstraintRefinement.run
def run (input : ScanInput) : ScanResult := Id.run do
  let variableCount := input.variableCount.toNat
  let solved := (input.words.extract 0 variableCount).map (· == 1)
  let mut edges : Array Edge := #[]
  for i in [variableCount:input.words.size:2] do
    edges := edges.push ⟨(input.words[i]?.getD 0).toNat, (input.words[i + 1]?.getD 0).toNat⟩
  return ⟨(next solved edges input.round.toNat).map fun (edge, bound) =>
    UInt64.ofNat (2 * edge + match bound with | .lower => 0 | .upper => 1)⟩

end ParserProofs.Runtime.DelegateConstraintRefinement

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

-- @describe word ParserProofs.Runtime.DelegateFactoryCandidateTiers.run
def run (input : ScanInput) : ScanResult :=
  match readCandidates input.words with
  | none => ⟨false, #[]⟩
  | some candidates =>
    let tiers := select candidates input.hasExplicitReceiver
    ⟨true, tiers.toArray.foldl (fun words tier =>
      (words.push (UInt64.ofNat tier.length)) ++ tier.toArray) #[]⟩

end ParserProofs.Runtime.DelegateFactoryCandidateTiers

namespace ParserProofs.Runtime.DelegateHandleStoragePlan

structure Input where
  ownerKind : Nat
  isObjectLiteralProperty : Bool
  hasFieldOffset : Bool
  hasDispatchReceiver : Bool
  hasImplicitReceiver : Bool
  hasEnumStorageName : Bool

structure Result where
  plan : Nat

-- @describe word ParserProofs.Runtime.DelegateHandleStoragePlan.run
def run (input : Input) : Result :=
  ⟨ParserProofs.DelegateHandleStoragePlan.choose
    input.ownerKind input.isObjectLiteralProperty input.hasFieldOffset
    input.hasDispatchReceiver input.hasImplicitReceiver input.hasEnumStorageName⟩

end ParserProofs.Runtime.DelegateHandleStoragePlan

namespace ParserProofs.Runtime.LazyDelegateArguments

structure Input where
  modeFlags : ByteArray

structure Result where
  lockSlot : UInt64

-- @describe word ParserProofs.Runtime.LazyDelegateArguments.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (ParserProofs.LazyDelegateArguments.lockSlot (input.modeFlags.toList.map (· == 1)))⟩

end ParserProofs.Runtime.LazyDelegateArguments
