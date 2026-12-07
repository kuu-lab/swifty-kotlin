import ParserProofs.DiamondOverride
import ParserProofs.Runtime.LeanBatch
import Std.Data.HashMap
import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.Runtime.DiamondOverrideFFI

open ParserProofs.DiamondOverride

private def readIDs (context : USize) (limit offset : Nat) : IO (List Nat × Nat) := do
  let count := (← LeanBatch.read context offset.toUSize).toNat
  let endIndex := offset + 1 + count
  if endIndex > limit then
    throw (IO.userError "Truncated diamond override symbol list")
  let mut ids := []
  for index in [offset + 1:endIndex] do
    ids := (← LeanBatch.read context index.toUSize).toNat :: ids
  return (ids.reverse, endIndex)

private def readProviders (context : USize) (limit offset : Nat) :
    IO (List InterfaceProvider × Nat) := do
  let count := (← LeanBatch.read context offset.toUSize).toNat
  let endIndex := offset + 1 + 5 * count
  if endIndex > limit then
    throw (IO.userError "Truncated diamond override providers")
  let mut providers := []
  for index in [0:count] do
    let base := offset + 1 + 5 * index
    let implementation := (← LeanBatch.read context base.toUSize).toNat
    let directInterface := (← LeanBatch.read context (base + 1).toUSize).toNat
    let ownerInterface := (← LeanBatch.read context (base + 2).toUSize).toNat
    let depth := (← LeanBatch.read context (base + 3).toUSize).toNat
    let flags ← LeanBatch.read context (base + 4).toUSize
    if flags >= 4 then
      throw (IO.userError "Invalid diamond override provider flags")
    providers := {
      implementation, directInterface, ownerInterface, depth
      isConcrete := flags &&& 1 != 0
      isOverride := flags &&& 2 != 0
    } :: providers
  return (providers.reverse, endIndex)

private def writeConflict (context : USize) (conflict : Option Conflict) : IO Unit := do
  let (kind, ids) : UInt64 × List Nat := match conflict with
    | none => (0, [])
    | some (.superclass providers) => (1, providers)
    | some (.interfaces providers) => (2, providers)
  LeanBatch.append context kind
  LeanBatch.append context (UInt64.ofNat ids.length)
  for id in ids do
    LeanBatch.append context (UInt64.ofNat id)

private structure ImplementationSummary where
  first : Option Nat := none
  second : Option Nat := none

private def ImplementationSummary.add (summary : ImplementationSummary) (implementation : Nat) :
    ImplementationSummary :=
  match summary.first with
  | none => ⟨some implementation, none⟩
  | some first =>
    if first == implementation || summary.second == some implementation then
      summary
    else if summary.second.isNone then
      ⟨some first, some implementation⟩
    else
      summary

private def ImplementationSummary.merge (left right : ImplementationSummary) : ImplementationSummary :=
  let withFirst := match right.first with
    | some implementation => left.add implementation
    | none => left
  match right.second with
  | some implementation => withFirst.add implementation
  | none => withFirst

private def ImplementationSummary.conflictsWith (summary : ImplementationSummary) (implementation : Nat) : Bool :=
  match summary.first with
  | none => false
  | some first =>
    first != implementation ||
      (match summary.second with
      | some second => second != implementation
      | none => false)

private def overrideImplementationMap (providers : List InterfaceProvider) :
    Std.HashMap Nat ImplementationSummary := Id.run do
  let mut result : Std.HashMap Nat ImplementationSummary := {}
  for provider in providers do
    if provider.isOverride then
      result := result.insert provider.ownerInterface
        ((result.getD provider.ownerInterface {}).add provider.implementation)
  return result

private def inheritedImplementations (ancestors : Std.HashMap Nat (Std.HashSet Nat))
    (overrideByOwner : Std.HashMap Nat ImplementationSummary) (owner : Nat) : ImplementationSummary := Id.run do
  let mut result : ImplementationSummary := {}
  for ancestor in ancestors.getD owner {} do
    result := result.merge (overrideByOwner.getD ancestor {})
  return result

private def fastUncoveredProviders (ancestors : Std.HashMap Nat (Std.HashSet Nat)) (covered : Nat → Bool)
    (providers : List InterfaceProvider) : List InterfaceProvider := Id.run do
  let overrideByOwner := overrideImplementationMap providers
  let mut cache : Std.HashMap Nat ImplementationSummary := {}
  let mut reversed : List InterfaceProvider := []
  for candidate in providers do
    if !covered candidate.ownerInterface then
      let inherited ← match cache[candidate.ownerInterface]? with
        | some summary => pure summary
        | none => do
          let summary := inheritedImplementations ancestors overrideByOwner candidate.ownerInterface
          cache := cache.insert candidate.ownerInterface summary
          pure summary
      if !inherited.conflictsWith candidate.implementation then
        reversed := candidate :: reversed
  return reversed.reverse

private def uniqueNatsInOrder (values : List Nat) : List Nat := Id.run do
  let mut seen : Std.HashSet Nat := {}
  let mut reversed := []
  for value in values do
    if !seen.contains value then
      seen := seen.insert value
      reversed := value :: reversed
  return reversed.reverse

private def fastClassify (superclassMembers : List Nat) (uncovered : List InterfaceProvider) :
    Option Conflict :=
  if !superclassMembers.isEmpty && uncovered.any (·.isConcrete) then
    some (.superclass (superclassMembers ++ uncovered.map (·.implementation)))
  else
    match (uncovered.map (·.depth)).min? with
    | none => none
    | some depth =>
      let nearest := uncovered.filter (·.depth == depth)
      let branches := uniqueNatsInOrder (nearest.map (·.directInterface))
      let implementations := uniqueNatsInOrder (nearest.map (·.implementation))
      if nearest.any (·.isConcrete) && 1 < implementations.length && 1 < branches.length then
        some (.interfaces (branches.mergeSort (· ≤ ·)))
      else none

private def fastDecide (ancestors : Std.HashMap Nat (Std.HashSet Nat)) (covered : Nat → Bool)
    (superclassMembers : List Nat) (providers : List InterfaceProvider) : Option Conflict :=
  fastClassify superclassMembers (fastUncoveredProviders ancestors covered providers)

@[export kswiftk_lean_diamond_override_compute]
def compute (context inputCount : USize) : IO Unit := do
  let limit := inputCount.toNat
  let bucketCount := (← LeanBatch.read context 0).toNat
  let ownerCount := (← LeanBatch.read context 1).toNat
  if 2 + 2 * ownerCount + 3 * bucketCount > limit then
    throw (IO.userError "Truncated diamond override input")
  let mut next := 2
  let mut ancestors : Std.HashMap Nat (Std.HashSet Nat) := {}
  for _ in [0:ownerCount] do
    let owner := (← LeanBatch.read context next.toUSize).toNat
    let (inherited, endIndex) ← readIDs context limit (next + 1)
    ancestors := ancestors.insert owner (Std.HashSet.ofList inherited)
    next := endIndex
  for _ in [0:bucketCount] do
    let (superclassMembers, coveredOffset) ← readIDs context limit next
    let (covered, providersOffset) ← readIDs context limit coveredOffset
    let (providers, endIndex) ← readProviders context limit providersOffset
    let coveredOwners := Std.HashSet.ofList covered
    writeConflict context (fastDecide ancestors coveredOwners.contains superclassMembers providers)
    next := endIndex
  if next != limit then
    throw (IO.userError "Trailing diamond override input")

end ParserProofs.Runtime.DiamondOverrideFFI
