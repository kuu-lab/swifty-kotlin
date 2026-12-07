import Init.Data.List.Lemmas
import Std.Data.HashMap
import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.MemberCallBinding

structure Candidate where
  symbol : UInt64
  owner : Option UInt64
  imported : Bool
  isExtension : Bool := false
  extensionArityMatches : Bool := false
  extensionSubtypeMatches : Bool := false
  extensionNominalMatches : Bool := false
  deriving DecidableEq, Repr

def bfsOwners (directSupertypes : UInt64 → List UInt64) (root : UInt64) (ownerLimit : Nat) : List UInt64 := Id.run do
  let mut queue := #[root]
  let mut cursor := 0
  let mut visitedReversed : List UInt64 := []
  let mut visited : Std.HashSet UInt64 := {}
  let mut pendingCounts : Std.HashMap UInt64 Nat := {(root, 1)}
  for _ in [0:ownerLimit] do
    if cursor >= queue.size then break
    let owner := queue[cursor]!
    cursor := cursor + 1
    pendingCounts := pendingCounts.insert owner ((pendingCounts.getD owner 0) - 1)
    if !visited.contains owner then
      visited := visited.insert owner
      visitedReversed := owner :: visitedReversed
      let next := (directSupertypes owner).filter fun supertype =>
        !visited.contains supertype && pendingCounts.getD supertype 0 == 0
      for supertype in next do
        queue := queue.push supertype
        pendingCounts := pendingCounts.insert supertype ((pendingCounts.getD supertype 0) + 1)
  return visitedReversed.reverse

def candidateBefore (left right : Candidate) : Bool :=
  if left.imported == right.imported then left.symbol ≤ right.symbol else left.imported

def extensionReceiverMatches
    (nameIsNullOrEmpty : Bool) (argumentCount : Nat) (candidate : Candidate) : Bool :=
  candidate.extensionArityMatches &&
    (candidate.extensionSubtypeMatches ||
      (argumentCount == 0 && nameIsNullOrEmpty && candidate.extensionNominalMatches))

def availableCandidates
    (owners : List UInt64) (nullableReceiver nameIsNullOrEmpty : Bool) (argumentCount : Nat)
    (candidates : List Candidate) : List Candidate :=
  let ownerSet := Std.HashSet.ofList owners
  (candidates.filter fun candidate =>
    if candidate.isExtension then
      nullableReceiver && extensionReceiverMatches nameIsNullOrEmpty argumentCount candidate
    else
      match candidate.owner with
      | some owner => ownerSet.contains owner
      | none => false).mergeSort candidateBefore

def selectFirstCompatible
    (candidates : List Candidate) (compatible : UInt64 → Bool) : Option Candidate :=
  candidates.find? fun candidate => compatible candidate.symbol

end ParserProofs.MemberCallBinding
