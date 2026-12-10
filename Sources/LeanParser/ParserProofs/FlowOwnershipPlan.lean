import Std.Data.HashMap
import Std.Data.HashSet

namespace ParserProofs.FlowOwnershipPlan

structure Family where
  root : Nat
  aliases : Array Nat

structure LiveOut where
  familyIndex : Nat
  values : Array Nat

def eligibleRootPositions (families : Array Family) (escaped : Array Nat) (sites : Array LiveOut) : Array Nat := Id.run do
  let mut escapedSet : Std.HashSet Nat := {}
  for value in escaped do
    escapedSet := escapedSet.insert value
  let mut sitesByFamily : Std.HashMap Nat (List LiveOut) := {}
  for site in sites do
    let familySites : List LiveOut := sitesByFamily.getD site.familyIndex []
    sitesByFamily := sitesByFamily.insert site.familyIndex (site :: familySites)
  let mut eligible := #[]
  for index in [0:families.size] do
    let family := families.getD index ⟨0, #[]⟩
    let mut aliasSet : Std.HashSet Nat := {}
    for alias in family.aliases do
      aliasSet := aliasSet.insert alias
    let escapes := family.aliases.any escapedSet.contains
    let familySites : List LiveOut := sitesByFamily.getD index []
    let outstanding := familySites.any fun site =>
      site.values.any fun value =>
        value != family.root && aliasSet.contains value
    if !escapes && !outstanding then
      eligible := eligible.push index
  return eligible

end ParserProofs.FlowOwnershipPlan
