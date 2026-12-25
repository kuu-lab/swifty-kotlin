import Std.Data.HashSet

section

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

end

section

set_option warningAsError true

namespace ParserProofs.RequiresOptInArguments

inductive Level where
  | warning
  | error
  deriving DecidableEq

def parseLevel (value : String) : Option Level :=
  let name := (value.splitOn ".").reverse.find? (!·.isEmpty)
  if name == some "WARNING" then some .warning
  else if name == some "ERROR" then some .error
  else none

inductive Argument where
  | positional (value : String)
  | namedMessage
  | namedLevel (value : String)
  | ignored

structure Selection where
  namedMessage : Option Nat := none
  positionalMessage : Option Nat := none
  namedLevel : Option Level := none
  positionalLevel : Option Level := none

def select (arguments : List Argument) : Option Nat × Level :=
  let selected := arguments.zipIdx.foldl (init := ({} : Selection)) fun state (argument, index) =>
    match argument with
    | .positional value =>
      { state with
        positionalMessage := state.positionalMessage.orElse fun _ => some index
        positionalLevel := state.positionalLevel.orElse fun _ => parseLevel value }
    | .namedMessage => { state with namedMessage := some index }
    | .namedLevel value => { state with namedLevel := some ((parseLevel value).getD .error) }
    | .ignored => state
  (selected.namedMessage.orElse fun _ => selected.positionalMessage,
    (selected.namedLevel.orElse fun _ => selected.positionalLevel).getD .error)

private def stepSelection (state : Selection) (entry : Argument × Nat) : Selection :=
  match entry.1 with
  | .positional value =>
    { state with
      positionalMessage := state.positionalMessage.orElse fun _ => some entry.2
      positionalLevel := state.positionalLevel.orElse fun _ => parseLevel value }
  | .namedMessage => { state with namedMessage := some entry.2 }
  | .namedLevel value => { state with namedLevel := some ((parseLevel value).getD .error) }
  | .ignored => state

private theorem select_eq_foldl (arguments : List Argument) :
    let selected := arguments.zipIdx.foldl stepSelection {}
    select arguments =
      (selected.namedMessage.orElse fun _ => selected.positionalMessage,
        (selected.namedLevel.orElse fun _ => selected.positionalLevel).getD .error) := rfl

theorem select_nil : select [] = (none, .error) := rfl

theorem select_append_ignored (arguments : List Argument) :
    select (arguments ++ [.ignored]) = select arguments := by
  rw [select_eq_foldl, select_eq_foldl]
  simp [List.zipIdx_append, List.foldl_append, stepSelection]

theorem select_append_namedMessage (arguments : List Argument) :
    (select (arguments ++ [.namedMessage])).1 = some arguments.length := by
  rw [select_eq_foldl]
  simp [List.zipIdx_append, List.foldl_append, stepSelection]

theorem select_append_namedLevel (arguments : List Argument) (value : String) :
    (select (arguments ++ [.namedLevel value])).2 = (parseLevel value).getD .error := by
  rw [select_eq_foldl]
  simp [List.zipIdx_append, List.foldl_append, stepSelection]

private theorem foldl_preserves_positionalMessage_some
    (entries : List (Argument × Nat)) (state : Selection) (idx : Nat)
    (hPos : state.positionalMessage = some idx) :
    (entries.foldl stepSelection state).positionalMessage = some idx := by
  induction entries generalizing state with
  | nil => exact hPos
  | cons entry rest ih =>
    rcases entry with ⟨arg, pos⟩
    apply ih
    cases arg <;> simp [stepSelection, hPos]

private theorem foldl_preserves_namedMessage_none
    (entries : List (Argument × Nat)) (state : Selection)
    (hNone : state.namedMessage = none)
    (hNoNamed : ∀ e ∈ entries, e.1 ≠ .namedMessage) :
    (entries.foldl stepSelection state).namedMessage = none := by
  induction entries generalizing state with
  | nil => exact hNone
  | cons entry rest ih =>
    rcases entry with ⟨arg, pos⟩
    have hHead : arg ≠ .namedMessage := hNoNamed (arg, pos) (by simp)
    have hRest : ∀ e ∈ rest, e.1 ≠ .namedMessage := fun e he => hNoNamed e (by simp [he])
    apply ih _ _ hRest
    cases arg with
    | namedMessage => exact absurd rfl hHead
    | positional _ | namedLevel _ | ignored => simp [stepSelection, hNone]

theorem select_first_positional_wins_without_namedMessage
    (value : String) (rest : List Argument)
    (hNoNamed : ∀ a ∈ rest, a ≠ .namedMessage) :
    (select (.positional value :: rest)).1 = some 0 := by
  rw [select_eq_foldl]
  simp only [List.zipIdx_cons, List.foldl_cons]
  have hStep : stepSelection {} (.positional value, 0) =
      { positionalMessage := some 0, positionalLevel := parseLevel value } := rfl
  rw [hStep]
  have hRestNoNamed : ∀ e ∈ rest.zipIdx 1, e.1 ≠ .namedMessage := by
    intro e he
    have hMem : e.1 ∈ rest := by
      rcases List.mem_zipIdx he with ⟨_, _, hEq⟩
      rw [hEq]
      exact List.getElem_mem _
    exact hNoNamed e.1 hMem
  have hNamed := foldl_preserves_namedMessage_none (rest.zipIdx 1)
    { positionalMessage := some 0, positionalLevel := parseLevel value } rfl hRestNoNamed
  have hPos := foldl_preserves_positionalMessage_some (rest.zipIdx 1)
    { positionalMessage := some 0, positionalLevel := parseLevel value } 0 rfl
  simp [hNamed, hPos]

end ParserProofs.RequiresOptInArguments

end
