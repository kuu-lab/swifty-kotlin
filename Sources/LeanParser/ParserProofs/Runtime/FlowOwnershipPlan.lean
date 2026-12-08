/-
Input layout: [expressionCount, familyCount, escapedCount, siteCount,
  familyRoot, familyAliasCount, familyAlias..., ..., escaped...,
  siteFamilyIndex, siteValueCount, siteValue..., ...].
Output contains eligible family positions.
-/
import ParserProofs.FlowOwnershipPlan

namespace ParserProofs.Runtime.FlowOwnershipPlan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  eligibleRoots : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def readIndices (values : Array UInt64) (size cursor count upperBound : Nat) :
    Option (Array Nat × Nat) := do
  guard (cursor ≤ size)
  guard (count ≤ size - cursor)
  let mut indices := #[]
  for offset in [:count] do
    let index := (inputAt values (cursor + offset)).toNat
    guard (index < upperBound)
    indices := indices.push index
  return (indices, cursor + count)

private def readFamilies (values : Array UInt64) (size cursor count expressionCount : Nat) :
    Option (Array ParserProofs.FlowOwnershipPlan.Family × Nat) := do
  guard (cursor ≤ size)
  guard (count ≤ (size - cursor) / 2)
  let mut families := #[]
  let mut next := cursor
  for _ in [:count] do
    guard (next + 2 ≤ size)
    let root := (inputAt values next).toNat
    let aliasCount := (inputAt values (next + 1)).toNat
    guard (root < expressionCount)
    guard (aliasCount ≤ size - next - 2)
    let (aliases, afterAliases) ← readIndices values size (next + 2) aliasCount expressionCount
    guard (aliases.contains root)
    families := families.push ⟨root, aliases⟩
    next := afterAliases
  return (families, next)

private def readSites (values : Array UInt64) (size cursor count familyCount expressionCount : Nat) :
    Option (Array ParserProofs.FlowOwnershipPlan.LiveOut × Nat) := do
  guard (cursor ≤ size)
  guard (count ≤ (size - cursor) / 2)
  let mut sites := #[]
  let mut next := cursor
  for _ in [:count] do
    guard (next + 2 ≤ size)
    let familyIndex := (inputAt values next).toNat
    let valueCount := (inputAt values (next + 1)).toNat
    guard (familyIndex < familyCount)
    guard (valueCount ≤ size - next - 2)
    let (values, afterValues) ← readIndices values size (next + 2) valueCount expressionCount
    sites := sites.push ⟨familyIndex, values⟩
    next := afterValues
  return (sites, next)

-- @describe word
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 4 then ⟨0, #[]⟩ else
  let expressionCount := (inputAt values 0).toNat
  let familyCount := (inputAt values 1).toNat
  let escapedCount := (inputAt values 2).toNat
  let siteCount := (inputAt values 3).toNat
  if familyCount > 0 && expressionCount == 0 then ⟨0, #[]⟩ else
  match readFamilies values values.size 4 familyCount expressionCount with
  | none => ⟨0, #[]⟩
  | some (families, afterFamilies) =>
    match readIndices values values.size afterFamilies escapedCount expressionCount with
    | none => ⟨0, #[]⟩
    | some (escaped, afterEscaped) =>
      match readSites values values.size afterEscaped siteCount familyCount expressionCount with
      | none => ⟨0, #[]⟩
      | some (sites, afterSites) =>
        if afterSites != values.size then ⟨0, #[]⟩ else
        let eligible := ParserProofs.FlowOwnershipPlan.eligibleRootPositions families escaped sites
        ⟨1, eligible.map UInt64.ofNat⟩

end ParserProofs.Runtime.FlowOwnershipPlan
