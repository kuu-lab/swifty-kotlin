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
  let inherits := fun owner ancestor => (ancestors.getD owner {}).contains ancestor
  for _ in [0:bucketCount] do
    let (superclassMembers, coveredOffset) ← readIDs context limit next
    let (covered, providersOffset) ← readIDs context limit coveredOffset
    let (providers, endIndex) ← readProviders context limit providersOffset
    let coveredOwners := Std.HashSet.ofList covered
    writeConflict context (decide inherits coveredOwners.contains superclassMembers providers)
    next := endIndex
  if next != limit then
    throw (IO.userError "Trailing diamond override input")

end ParserProofs.Runtime.DiamondOverrideFFI
