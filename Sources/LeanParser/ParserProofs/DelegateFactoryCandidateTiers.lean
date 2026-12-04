import Std.Data.HashSet.Basic

namespace ParserProofs.DelegateFactoryCandidateTiers

abbrev Tier := List UInt64

structure VisibleCandidates where
  localFactories : Tier
  receiver : Tier
  implicitReceivers : List Tier
  scope : Tier
  constructors : Tier

def orderedTiers (candidates : VisibleCandidates) (hasExplicitReceiver : Bool) : List Tier :=
  if hasExplicitReceiver then [candidates.scope]
  else
    [candidates.localFactories, candidates.receiver] ++ candidates.implicitReceivers ++
      [candidates.scope, candidates.constructors]

def select (candidates : VisibleCandidates) (hasExplicitReceiver : Bool) : List Tier := Id.run do
  let mut seen : Std.HashSet UInt64 := {}
  let mut selected : List Tier := []
  for tier in orderedTiers candidates hasExplicitReceiver do
    let mut distinct : Tier := []
    for symbol in tier do
      if !seen.contains symbol then
        seen := seen.insert symbol
        distinct := symbol :: distinct
    if !distinct.isEmpty then
      selected := distinct.reverse :: selected
  return selected.reverse

theorem explicitDependsOnScope (first second : VisibleCandidates) (sameScope : first.scope = second.scope) :
    select first true = select second true := by
  simp [select, orderedTiers, sameScope]

end ParserProofs.DelegateFactoryCandidateTiers
