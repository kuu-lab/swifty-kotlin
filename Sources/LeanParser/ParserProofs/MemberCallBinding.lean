import Init.Data.List.Lemmas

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

def bfsOwners.go (directSupertypes : UInt64 → List UInt64) : Nat → List UInt64 → List UInt64 → List UInt64
  | 0, _, visited => visited
  | Nat.succ _, [], visited => visited
  | fuel + 1, owner :: pending, visited =>
    if owner ∈ visited then
      go directSupertypes fuel pending visited
    else
      let nextVisited := visited ++ [owner]
      let next := (directSupertypes owner).filter fun supertype =>
        supertype ∉ nextVisited && supertype ∉ pending
      go directSupertypes fuel (pending ++ next) nextVisited

def bfsOwners (directSupertypes : UInt64 → List UInt64) (root : UInt64) (ownerLimit : Nat) : List UInt64 :=
  bfsOwners.go directSupertypes ownerLimit [root] []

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
  (candidates.filter fun candidate =>
    if candidate.isExtension then
      nullableReceiver && extensionReceiverMatches nameIsNullOrEmpty argumentCount candidate
    else
      match candidate.owner with
      | some owner => owner ∈ owners
      | none => false).mergeSort candidateBefore

def selectFirstCompatible
    (candidates : List Candidate) (compatible : UInt64 → Bool) : Option Candidate :=
  candidates.find? fun candidate => compatible candidate.symbol

end ParserProofs.MemberCallBinding
