import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.AnnotationOptInDiagnosticMarkers

def choose (markerKeys : Array UInt64) (requiredMarkerCount : Nat) : Array UInt64 := Id.run do
  if requiredMarkerCount > markerKeys.size then
    return #[]
  let required := markerKeys.extract 0 requiredMarkerCount
  let optedIn := markerKeys.extract requiredMarkerCount markerKeys.size
  let mut optedInSet : Std.HashSet UInt64 := {}
  for marker in optedIn do
    optedInSet := optedInSet.insert marker
  let mut seen : Std.HashSet UInt64 := {}
  let mut selected : Array UInt64 := #[]
  for marker in required do
    if !optedInSet.contains marker && !seen.contains marker then
      seen := seen.insert marker
      selected := selected.push marker
  return selected

private theorem choose_fold (markerKeys : Array UInt64) (requiredMarkerCount : Nat) :
    choose markerKeys requiredMarkerCount =
      if requiredMarkerCount > markerKeys.size then #[]
      else
        let required := markerKeys.extract 0 requiredMarkerCount
        let optedIn := markerKeys.extract requiredMarkerCount markerKeys.size
        let optedInSet := optedIn.foldl (fun (seen : Std.HashSet UInt64) marker => seen.insert marker) ∅
        (required.foldl (fun (state : Std.HashSet UInt64 × Array UInt64) marker =>
          if !optedInSet.contains marker && !state.1.contains marker then
            (state.1.insert marker, state.2.push marker)
          else state) (∅, #[])).2 := by
  have branch (optedInSet : Std.HashSet UInt64)
      (state : Std.HashSet UInt64 × Array UInt64) (marker : UInt64) :
      (if !optedInSet.contains marker && !state.1.contains marker then
        (pure (.yield (state.1.insert marker, state.2.push marker)) :
          Id (ForInStep (Std.HashSet UInt64 × Array UInt64)))
      else pure (.yield state)) =
        pure (.yield (if !optedInSet.contains marker && !state.1.contains marker then
          (state.1.insert marker, state.2.push marker) else state)) := by
    split <;> rfl
  simp only [choose, branch, Array.forIn_pure_yield_eq_foldl]
  split <;> rfl

theorem optedIn_markers_are_omitted_instance :
    choose #[0, 1, 2, 1, 0] 3 = #[2] := by
  simp [choose_fold]

theorem first_required_occurrence_wins_in_input_order_instance :
    choose #[7, 2, 7, 3, 2] 5 = #[7, 2, 3] := by
  simp [choose_fold, Std.HashSet.mem_insert]

theorem malformed_input_has_no_plan_instance :
    choose #[1, 2] 3 = #[] := by
  simp [choose_fold]

end ParserProofs.AnnotationOptInDiagnosticMarkers
