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

theorem optedIn_markers_are_omitted_instance :
    choose #[0, 1, 2, 1, 0] 3 = #[2] := by native_decide

theorem first_required_occurrence_wins_in_input_order_instance :
    choose #[7, 2, 7, 3, 2] 5 = #[7, 2, 3] := by native_decide

theorem malformed_input_has_no_plan_instance :
    choose #[1, 2] 3 = #[] := by native_decide

end ParserProofs.AnnotationOptInDiagnosticMarkers
