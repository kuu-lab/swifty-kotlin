import ParserProofs.AndroidSDKVersion

namespace ParserProofs.AndroidSDKPlatform

open ParserProofs.AndroidSDKVersion

inductive Selection where
  | empty
  | selected (index : Nat)
  | requestedMissing (installed : List Nat)
  deriving DecidableEq

def select (versions : List AVBytes) (requested : Option AVBytes) : Selection :=
  let indexed := versions.zipIdx
  match requested with
  | some version =>
    match indexed.find? (fun candidate => avPlatformVersionMatches candidate.1 version) with
    | some candidate => .selected candidate.2
    | none =>
      let installed := indexed.mergeSort (fun left right => !avVersionAscending left.1 right.1)
      .requestedMissing (installed.map Prod.snd)
  | none =>
    match indexed with
    | [] => .empty
    | first :: rest =>
      let latest := rest.foldl (fun best candidate =>
        if avVersionAscending best.1 candidate.1 then candidate else best) first
      .selected latest.2

theorem explicit_selection_uses_first_normalized_match :
    select (["34", "35.0", "35"].map avBytes) (some (avBytes "35")) = .selected 1 ∧
    select (["34", "35", "35.0"].map avBytes) (some (avBytes "35.0")) = .selected 1 := by
  native_decide

theorem automatic_selection_keeps_first_maximum :
    select (["9", "10.00", "10", "10.0", "10.00"].map avBytes) none = .selected 1 := by
  native_decide

theorem missing_platform_lists_installed_in_descending_order :
    select (["9", "10.0", "10.x", "10.00", "10"].map avBytes) (some (avBytes "99")) =
      .requestedMissing [3, 1, 2, 4, 0] := by
  native_decide

theorem empty_selection (requested : AVBytes) :
    select [] none = .empty ∧ select [] (some requested) = .requestedMissing [] := by
  simp [select, List.mergeSort]

end ParserProofs.AndroidSDKPlatform
