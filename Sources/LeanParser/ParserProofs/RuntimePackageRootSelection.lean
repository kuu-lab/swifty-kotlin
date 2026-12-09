namespace ParserProofs.RuntimePackageRootSelection

structure Candidate where
  origin : Nat
  status : Nat
  deriving Repr, BEq

def statusAt (candidates : Array Candidate) (position : Nat) : Nat :=
  (candidates[position]?).map Candidate.status |>.getD 0

def indicesForOrigin (candidates : Array Candidate) (origin : Nat) : List Nat :=
  (List.range candidates.size).filter fun position =>
    ((candidates[position]?).map Candidate.origin |>.getD 3) == origin

def searchOrder (hasExecutable : Bool) : Array Nat :=
  if hasExecutable then #[0, 1] else #[1]

def orderedSearchIndices (candidates : Array Candidate) : List Nat :=
  indicesForOrigin candidates 0 ++
    indicesForOrigin candidates 1 ++
    indicesForOrigin candidates 3

def firstWithStatus (candidates : Array Candidate) (status : Nat) : Option Nat :=
  (orderedSearchIndices candidates).find? fun position => statusAt candidates position == status

def explicitIndex (candidates : Array Candidate) : Option Nat :=
  (indicesForOrigin candidates 2).find? fun _ => true

def select (isOverride : Bool) (candidates : Array Candidate) : Array Nat :=
  if isOverride then
    match explicitIndex candidates with
    | none => #[3, 0]
    | some position =>
      match statusAt candidates position with
      | 1 => #[4, position]
      | 2 => #[5, position]
      | _ => #[3, position]
  else
    match firstWithStatus candidates 1 with
    | some position => #[1, position]
    | none =>
      match firstWithStatus candidates 2 with
      | some position => #[2, position]
      | none => #[0, 0]

theorem searchOrder_executable_before_source :
    searchOrder true = #[0, 1] ∧ searchOrder false = #[1] := by
  native_decide

theorem executable_candidate_wins_even_when_listed_after_source :
    select false #[{ origin := 1, status := 1 }, { origin := 0, status := 1 }] = #[1, 1] := by
  native_decide

theorem source_candidate_follows_rejected_executable :
    select false #[{ origin := 1, status := 1 }, { origin := 0, status := 2 }] = #[1, 0] := by
  native_decide

theorem first_rejection_follows_search_priority :
    select false #[{ origin := 1, status := 2 }, { origin := 0, status := 2 }] = #[2, 1] := by
  native_decide

theorem explicit_override_blocks_normal_candidates :
    select true #[{ origin := 1, status := 1 }, { origin := 2, status := 2 }] = #[5, 1] := by
  native_decide

end ParserProofs.RuntimePackageRootSelection
