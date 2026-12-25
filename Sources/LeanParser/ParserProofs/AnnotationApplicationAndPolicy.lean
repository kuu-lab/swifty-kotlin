import Std.Data.HashSet.Lemmas
import Std.Data.HashSet

section

/- Original module: AnnotationApplicationPlans. -/

/-! Annotation application: factory phases and duplicate/repeatability decisions. -/

section
set_option warningAsError true

namespace ParserProofs.AnnotationFactoryStages

inductive Phase where
  | record
  | typeCheck
  | runtimeFactory
  deriving DecidableEq

inductive Decision where
  | skip
  | metadata
  | dedicatedJSValidation
  | resolveConstruction
  | continueTypeChecking
  | createRuntimeFactory
  deriving DecidableEq

structure Input where
  phase : Phase
  recordFQName : List UInt8
  resolvedFQName : List UInt8
  argumentCount : Nat
  useSiteTarget : List UInt8
  factoryAlreadyExists : Bool
  annotationClassExists : Bool
  constructionTokensExist : Bool
  availableConstructorExists : Bool
  typeCheckSucceeded : Bool
  runtimeRetention : Bool
  deriving DecidableEq

private def utf8 (text : String) : List UInt8 := text.toUTF8.toList

def hasDedicatedJSValidation (input : Input) : Bool :=
  let name := input.resolvedFQName
  let hasArguments := input.argumentCount > 0
  if name == utf8 "kotlin.js.JsFileName" then true
  else if name == utf8 "kotlin.js.JsExport" || name == utf8 "kotlin.js.ExperimentalJsExport" ||
      name == utf8 "kotlin.js.JsStatic" || name == utf8 "kotlin.js.ExperimentalJsStatic" then hasArguments
  else name == utf8 "kotlin.js.ExperimentalJsFileName" &&
      input.useSiteTarget == utf8 "file" && hasArguments

def decide (input : Input) : Decision :=
  match input.phase with
  | .record =>
    if input.factoryAlreadyExists then .skip
    else if input.recordFQName == utf8 "kotlin.Metadata" then .metadata
    else .resolveConstruction
  | .typeCheck =>
    if input.factoryAlreadyExists then .skip
    else if !input.annotationClassExists || !input.constructionTokensExist || !input.availableConstructorExists then .skip
    else if hasDedicatedJSValidation input then .dedicatedJSValidation
    else .continueTypeChecking
  | .runtimeFactory =>
    if input.factoryAlreadyExists || !input.typeCheckSucceeded || !input.runtimeRetention then .skip
    else .createRuntimeFactory

private def ordinary : Input := {
  phase := .typeCheck
  recordFQName := utf8 "sample.Tag"
  resolvedFQName := utf8 "sample.Tag"
  argumentCount := 0
  useSiteTarget := utf8 ""
  factoryAlreadyExists := false
  annotationClassExists := true
  constructionTokensExist := true
  availableConstructorExists := true
  typeCheckSucceeded := false
  runtimeRetention := false
}

theorem metadata_is_handled_before_construction_resolution :
    decide { ordinary with phase := .record, recordFQName := utf8 "kotlin.Metadata" } = .metadata := by
  decide +kernel

theorem existing_factory_skips_repeated_type_check :
    decide { ordinary with factoryAlreadyExists := true } = .skip := by
  decide +kernel

theorem js_export_arguments_use_dedicated_validation :
    decide { ordinary with resolvedFQName := utf8 "kotlin.js.JsExport", argumentCount := 1 } =
      .dedicatedJSValidation := by
  decide +kernel

theorem js_file_name_is_always_dedicated :
    decide { ordinary with resolvedFQName := utf8 "kotlin.js.JsFileName" } = .dedicatedJSValidation := by
  decide +kernel

theorem experimental_js_file_name_is_dedicated_only_on_file :
    decide { ordinary with
      resolvedFQName := utf8 "kotlin.js.ExperimentalJsFileName"
      argumentCount := 1
      useSiteTarget := utf8 "file" } = .dedicatedJSValidation ∧
    decide { ordinary with
      resolvedFQName := utf8 "kotlin.js.ExperimentalJsFileName"
      argumentCount := 1
      useSiteTarget := utf8 "class" } = .continueTypeChecking := by
  decide +kernel

theorem eligible_ordinary_annotation_continues_type_checking :
    decide ordinary = .continueTypeChecking := by
  decide +kernel

theorem runtime_factory_requires_success_and_runtime_retention :
    decide { ordinary with
      phase := .runtimeFactory
      typeCheckSucceeded := true
      runtimeRetention := true } = .createRuntimeFactory ∧
    decide { ordinary with
      phase := .runtimeFactory
      typeCheckSucceeded := false
      runtimeRetention := true } = .skip ∧
    decide { ordinary with
      phase := .runtimeFactory
      typeCheckSucceeded := true
      runtimeRetention := false } = .skip ∧
    decide { ordinary with
      phase := .runtimeFactory
      factoryAlreadyExists := true
      typeCheckSucceeded := true
      runtimeRetention := true } = .skip := by
  decide +kernel

end ParserProofs.AnnotationFactoryStages
end

section
namespace ParserProofs.AnnotationRepeatability

abbrev UseSite := UInt64 × UInt64

private def markDuplicate (state : Std.HashSet UseSite × Array Bool) (use : UseSite) :
    Std.HashSet UseSite × Array Bool :=
  let (duplicate, seen) := state.1.containsThenInsert use
  (seen, state.2.push duplicate)

def duplicateMask (uses : Array UseSite) : Array Bool :=
  (uses.foldl markDuplicate (∅, #[])).2

def duplicateMaskSpec (seen : List UseSite) : List UseSite → List Bool
  | [] => []
  | use :: rest => seen.contains use :: duplicateMaskSpec (use :: seen) rest

private theorem fold_matches (uses seen : List UseSite) (set : Std.HashSet UseSite)
    (h : ∀ key, set.contains key = seen.contains key) (out : Array Bool) :
    (uses.foldl markDuplicate (set, out)).2.toList = out.toList ++ duplicateMaskSpec seen uses := by
  induction uses generalizing seen set out with
  | nil => simp [duplicateMaskSpec]
  | cons use rest ih =>
    simp only [List.foldl_cons, markDuplicate, Std.HashSet.containsThenInsert_fst,
      Std.HashSet.containsThenInsert_snd]
    rw [ih (use :: seen) (set.insert use) ?_ (out.push (set.contains use))]
    · simp [duplicateMaskSpec, h]
    · intro key
      rw [Std.HashSet.contains_insert, h]
      by_cases same : use = key
      · subst key
        simp
      · simp [same, Ne.symm same]

theorem duplicateMask_eq_spec (uses : Array UseSite) :
    (duplicateMask uses).toList = duplicateMaskSpec [] uses.toList := by
  rw [duplicateMask, ← Array.foldl_toList, fold_matches uses.toList [] ∅ (by simp)]
  rfl

def rejectDuplicate (hasRepeatable hasJvmRepeatable : Bool) : Bool :=
  !hasRepeatable && !hasJvmRepeatable

theorem rejectDuplicate_iff (hasRepeatable hasJvmRepeatable : Bool) :
    rejectDuplicate hasRepeatable hasJvmRepeatable = true ↔
      hasRepeatable = false ∧ hasJvmRepeatable = false := by
  cases hasRepeatable <;> cases hasJvmRepeatable <;> decide

end ParserProofs.AnnotationRepeatability
end

end

section

/- Original module: AnnotationDiagnosticPolicyPlans. -/

section

/- Original module: OptInDiagnosticPlans. -/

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

end

section

/- Original module: SuppressionRange. -/

-- KUU-4878: the suppression matching decision. A suppression entry applies to
-- a diagnostic only when the entry's range contains the diagnostic's range
-- within the same file and the severity constraint is satisfied; the proofs
-- pin that neither another file nor an out-of-range position nor a severity
-- mismatch can ever be suppressed.

namespace ParserProofs

/-- One suppression entry: file, offset range, and severity constraint
    (0 = unconstrained). -/
structure SuppressionEntry where
  file : Nat
  startOff : Nat
  endOff : Nat
  severityConstraint : Nat
  deriving DecidableEq

/-- The severity constraint: unconstrained entries match every severity,
    constrained entries match exactly one. -/
def severityMatches (constraint severity : Nat) : Bool :=
  constraint == 0 || constraint == severity

/-- Range containment within one file: the file must be the same and the
    diagnostic's offsets must lie inside the entry's range. -/
def rangeContains (entry : SuppressionEntry) (queryFile queryStart queryEnd : Nat) : Bool :=
  entry.file == queryFile && entry.startOff <= queryStart && queryEnd <= entry.endOff

/-- One entry matches a diagnostic when both the range containment and the
    severity constraint hold. -/
def entryMatches (entry : SuppressionEntry) (queryFile queryStart queryEnd querySeverity : Nat) : Bool :=
  rangeContains entry queryFile queryStart queryEnd && severityMatches entry.severityConstraint querySeverity

/-- The suppression decision: any entry matching the diagnostic suppresses it. -/
def suppressionApplies (entries : List SuppressionEntry) (queryFile queryStart queryEnd querySeverity : Nat) : Bool :=
  entries.any fun entry => entryMatches entry queryFile queryStart queryEnd querySeverity

/-- The position comparison is exact: matching containment is decided by
    positions alone, so the same positions in the same order always yield
    the same verdict. -/
theorem position_comparison_exact (entry : SuppressionEntry) (qf qs qe : Nat) :
    rangeContains entry qf qs qe = true
      ↔ entry.file = qf ∧ entry.startOff ≤ qs ∧ qe ≤ entry.endOff := by
  simp [rangeContains, Bool.and_eq_true, beq_iff_eq, and_assoc]

/-- A different file is never contained — suppressions cannot leak across
    files. -/
theorem cross_file_never_contained (entry : SuppressionEntry) (qf qs qe : Nat)
    (h : entry.file ≠ qf) :
    rangeContains entry qf qs qe = false := by
  simp [rangeContains, h]

/-- Out-of-range positions are never contained. -/
theorem outside_range_never_contained (entry : SuppressionEntry) (qf qs qe : Nat)
    (h : entry.startOff > qs ∨ qe > entry.endOff) :
    rangeContains entry qf qs qe = false := by
  simp only [rangeContains]
  cases h with
  | inl hlt =>
      have : ¬ entry.startOff ≤ qs := Nat.not_le_of_gt hlt
      simp [this]
  | inr hgt =>
      have : ¬ qe ≤ entry.endOff := Nat.not_le_of_gt hgt
      simp [this]

/-- A severity mismatch never satisfies a constrained entry. -/
theorem severity_mismatch_never_matches (constraint severity : Nat)
    (hc : constraint ≠ 0) (hm : constraint ≠ severity) :
    severityMatches constraint severity = false := by
  simp [severityMatches, hc, hm]

/-- An unconstrained entry matches every severity. -/
theorem unconstrained_matches_any (severity : Nat) :
    severityMatches 0 severity = true := by
  simp [severityMatches]

/-- No entries means no suppression. -/
theorem empty_never_suppresses (qf qs qe qsev : Nat) :
    suppressionApplies [] qf qs qe qsev = false := by
  simp [suppressionApplies]

/-- A matching entry in the list suppresses the diagnostic. -/
theorem matching_entry_suppresses (entries : List SuppressionEntry) (entry : SuppressionEntry)
    (qf qs qe qsev : Nat)
    (hmem : entry ∈ entries)
    (hmatch : entryMatches entry qf qs qe qsev = true) :
    suppressionApplies entries qf qs qe qsev = true := by
  simp only [suppressionApplies, List.any_eq_true]
  exact ⟨entry, hmem, hmatch⟩

/-- Entries confined to another file can never suppress: file isolation holds
    for the whole list, not just one entry. -/
theorem foreign_file_never_suppresses (entries : List SuppressionEntry)
    (qf qs qe qsev : Nat)
    (h : ∀ entry ∈ entries, entry.file ≠ qf) :
    suppressionApplies entries qf qs qe qsev = false := by
  simp only [suppressionApplies, List.any_eq_false]
  intro entry hmem
  have hfile := cross_file_never_contained entry qf qs qe (h entry hmem)
  simp [entryMatches, hfile]

end ParserProofs

end

end
