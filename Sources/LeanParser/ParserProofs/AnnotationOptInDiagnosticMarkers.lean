set_option warningAsError true

namespace ParserProofs.AnnotationOptInDiagnosticMarkers

def chooseLoop (required optedIn : Array UInt64) (index : Nat)
    (seen selected : Array UInt64) : Array UInt64 :=
  if index >= required.size then
    selected
  else
    let marker := required[index]!
    if optedIn.contains marker || seen.contains marker then
      chooseLoop required optedIn (index + 1) seen selected
    else
      chooseLoop required optedIn (index + 1) (seen.push marker) (selected.push marker)
termination_by required.size - index

def choose (markerKeys : Array UInt64) (requiredMarkerCount : Nat) : Array UInt64 :=
  if requiredMarkerCount > markerKeys.size then
    #[]
  else
    let required := markerKeys.extract 0 requiredMarkerCount
    let optedIn := markerKeys.extract requiredMarkerCount markerKeys.size
    chooseLoop required optedIn 0 #[] #[]

theorem optedIn_markers_are_omitted_instance :
    choose #[0, 1, 2, 1, 0] 3 = #[2] := by native_decide

theorem first_required_occurrence_wins_in_input_order_instance :
    choose #[7, 2, 7, 3, 2] 5 = #[7, 2, 3] := by native_decide

theorem malformed_input_has_no_plan_instance :
    choose #[1, 2] 3 = #[] := by native_decide

end ParserProofs.AnnotationOptInDiagnosticMarkers
