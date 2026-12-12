set_option warningAsError true

/-
Callable-reference text operation selection for the JVM backend.

This module is the Lean source of truth for the target selection formerly
hardcoded in `JVMTextReferences.textReferenceTarget` (Swift). The selection
mirrors the production ordering contract:

  1. Declarations win first: a text library entry is resolved before any
     operation scan, choosing either the `charIteratorNext` adaptation or the
     facade shape, and never falling through to the operation scan.
  2. Without a library entry, only declarations inside `<kswiftk-jvm>/text`
     sources participate, the receiver reference name must map to one of the
     known text receiver spellings, and the operation table is scanned in
     declaration order.
  3. An exact-parameter match anywhere in the table beats every trailing
     default (fallback) candidate, regardless of their relative positions.
  4. The trailing-default scan only tolerates omitted parameters at the tail,
     each of which must carry a fallback, and prefix parameters must match
     exactly without variadic tolerance.
-/
namespace ParserProofs.TextReferenceSelection

/-- Facts about a `textLibraryMethods` entry needed for the target decision.
    `adaptation` is encoded losslessly for this decision: 0 = no adaptation,
    1 = `charIteratorNext`, 2 = any other adaptation string. -/
structure LibraryFacts where
  adaptation : Nat
  hasExtensionReceiver : Bool
  methodIsStatic : Bool
  methodIsConstructor : Bool
  methodIsSuspend : Bool
  owner : String
  name : String
  anyVarargDeclarations : Bool
  deriving Repr

/-- The non-library query: declaration-site path, receiver identity, the
    referenced function name, and the descriptors of the supplied value
    parameters in order. -/
structure Query where
  sourcePath : Option String
  receiverReferenceName : Option String
  receiverIsNullable : Bool
  functionName : String
  parameterDescriptors : List String
  deriving Repr

/-- One operation-table parameter reduced to what selection inspects. -/
structure CandidateParameter where
  descriptor : String
  variadic : Bool
  hasFallback : Bool
  deriving Repr, DecidableEq

/-- One operation-table row reduced to what selection inspects. -/
structure Candidate where
  name : String
  receiver : String
  parameters : List CandidateParameter
  deriving Repr, DecidableEq

/-- The selection result. `operation index` indexes the candidate table in
    the order the Swift side encoded it. -/
inductive Target where
  | none
  | charIteratorNext
  | facade
  | operation (index : Nat)
  deriving Repr, DecidableEq

def adaptationNone := 0
def adaptationCharIteratorNext := 1
def adaptationOther := 2

def textOwnerPrefix := "kotlin/text/"
def textSourcePrefix := "<kswiftk-jvm>/text"

/-- Receiver reference-name mapping: `CharArray` ignores nullability exactly
    like the production switch, while the two reference receivers spell their
    nullable form with a trailing `?`. Anything else rejects the query. -/
def receiverNameOf (referenceName : String) (isNullable : Bool) : Option String :=
  if referenceName == "[C" then
    some "CharArray"
  else if referenceName == "java/lang/CharSequence" then
    some (if isNullable then "CharSequence?" else "CharSequence")
  else if referenceName == "java/lang/String" then
    some (if isNullable then "String?" else "String")
  else
    none

/-- Library-entry selection: the `charIteratorNext` adaptation wins outright;
    otherwise every facade gate must hold. A failing entry rejects the target
    instead of falling through to the operation scan (declaration priority). -/
def selectLibrary (facts : LibraryFacts) : Target :=
  if facts.adaptation == adaptationCharIteratorNext then
    .charIteratorNext
  else if facts.adaptation == adaptationNone &&
      facts.hasExtensionReceiver &&
      facts.methodIsStatic &&
      !facts.methodIsConstructor &&
      !facts.methodIsSuspend &&
      textOwnerPrefix.isPrefixOf facts.owner &&
      !(facts.name.contains '$') &&
      !facts.anyVarargDeclarations then
    .facade
  else
    .none

/-- Exact parameter correspondence: a variadic parameter also accepts the
    already-spread array shape `[` + element descriptor. -/
def exactParameterMatch (actual : String) (parameter : CandidateParameter) : Bool :=
  actual == parameter.descriptor ||
    (parameter.variadic && actual == "[" ++ parameter.descriptor)

/-- Exact row match: same name, same receiver spelling, identical arity, and
    pairwise parameter correspondence. -/
def exactMatch (name receiver : String) (actuals : List String) (candidate : Candidate) : Bool :=
  candidate.name == name &&
    candidate.receiver == receiver &&
    candidate.parameters.length == actuals.length &&
    ((actuals.zip candidate.parameters).all fun pair =>
      exactParameterMatch pair.1 pair.2)

/-- Trailing-default row match: strictly fewer supplied parameters, each
    supplied prefix parameter matching exactly without variadic tolerance,
    and every omitted tail parameter carrying a fallback. -/
def defaultedMatch (name receiver : String) (actuals : List String) (candidate : Candidate) : Bool :=
  candidate.name == name &&
    candidate.receiver == receiver &&
    decide (candidate.parameters.length > actuals.length) &&
    ((actuals.zip candidate.parameters).all fun pair =>
      pair.1 == pair.2.descriptor && !pair.2.variadic) &&
    (candidate.parameters.drop actuals.length).all fun parameter =>
      parameter.hasFallback

/-- First table index satisfying `pred`, scanning in declaration order. -/
def scanOperations (pred : Candidate → Bool) : List Candidate → Nat → Option Nat
  | [], _ => none
  | candidate :: rest, index =>
    if pred candidate then some index else scanOperations pred rest (index + 1)

/-- Operation selection: the exact scan covers the whole table before the
    trailing-default scan starts, so an exact match anywhere outranks every
    defaulted candidate. -/
def selectOperation (candidates : List Candidate) (name receiver : String) (actuals : List String) : Option Nat :=
  match scanOperations (exactMatch name receiver actuals) candidates 0 with
  | some index => some index
  | none => scanOperations (defaultedMatch name receiver actuals) candidates 0

/-- Full target selection: library entries first, otherwise the text-source
    gate, receiver mapping, and the ordered operation scan. -/
def selectTarget (libraryEntry : Option LibraryFacts) (query : Query) (candidates : List Candidate) : Target :=
  match libraryEntry with
  | some facts => selectLibrary facts
  | none =>
    match query.sourcePath with
    | none => .none
    | some path =>
      if !textSourcePrefix.isPrefixOf path then
        .none
      else
        match query.receiverReferenceName with
        | none => .none
        | some referenceName =>
          match receiverNameOf referenceName query.receiverIsNullable with
          | none => .none
          | some receiver =>
            match selectOperation candidates query.functionName receiver query.parameterDescriptors with
            | some index => .operation index
            | none => .none

-- Scan ordering lemmas

/-- A failed scan means no element of the list satisfies the predicate. -/
theorem scanOperations_none_complete (pred : Candidate → Bool) :
    ∀ (candidates : List Candidate) (start : Nat),
      scanOperations pred candidates start = none →
        ∀ candidate ∈ candidates, pred candidate = false := by
  intro candidates
  induction candidates with
  | nil =>
    intro start _ candidate member
    cases member
  | cons head tail ih =>
    intro start scan candidate member
    cases headMatch : pred head with
    | true =>
      simp [scanOperations, headMatch] at scan
    | false =>
      have tailScan : scanOperations pred tail (start + 1) = none := by
        simpa [scanOperations, headMatch] using scan
      simp only [List.mem_cons] at member
      rcases member with same | member
      · subst candidate
        exact headMatch
      · exact ih (start + 1) tailScan candidate member

/-- A successful scan means some element of the list satisfies the predicate. -/
theorem scanOperations_some_exists (pred : Candidate → Bool) :
    ∀ (candidates : List Candidate) (start : Nat),
      (∃ candidate ∈ candidates, pred candidate = true) →
        scanOperations pred candidates start ≠ none := by
  intro candidates
  induction candidates with
  | nil =>
    intro start witness
    rcases witness with ⟨candidate, member, _⟩
    cases member
  | cons head tail ih =>
    intro start witness
    cases headMatch : pred head with
    | true =>
      simp [scanOperations, headMatch]
    | false =>
      have tailWitness : ∃ candidate ∈ tail, pred candidate = true := by
        rcases witness with ⟨candidate, member, matched⟩
        simp only [List.mem_cons] at member
        rcases member with same | member
        · subst candidate
          simp [headMatch] at matched
        · exact ⟨candidate, member, matched⟩
      have tailScan := ih (start + 1) tailWitness
      simp [scanOperations, headMatch]
      exact tailScan

/-- A successful scan splits the list into a non-matching prefix, the first
    match at the scanned index, and an unexamined suffix. -/
theorem scanOperations_split (pred : Candidate → Bool) :
    ∀ (candidates : List Candidate) (start : Nat) (result : Nat),
      scanOperations pred candidates start = some result →
        ∃ (pre : List Candidate) (post : List Candidate) (candidate : Candidate),
          candidates = pre ++ candidate :: post ∧
            start + pre.length = result ∧
            pred candidate = true ∧
            ∀ element ∈ pre, pred element = false := by
  intro candidates
  induction candidates with
  | nil =>
    intro start result scan
    simp [scanOperations] at scan
  | cons head tail ih =>
    intro start result scan
    cases headMatch : pred head with
    | true =>
      have scanEq : scanOperations pred (head :: tail) start = some start := by
        simp [scanOperations, headMatch]
      have scanSome : some start = some result := by
        rw [scanEq] at scan
        exact scan
      have : result = start := (Option.some.inj scanSome).symm
      subst this
      exact ⟨[], tail, head, rfl, rfl, headMatch, fun element member => by cases member⟩
    | false =>
      have tailScan : scanOperations pred tail (start + 1) = some result := by
        simpa [scanOperations, headMatch] using scan
      rcases ih (start + 1) result tailScan with ⟨pre, post, candidate, split, indexEq, matched, preFails⟩
      refine ⟨head :: pre, post, candidate, by simp [split], ?_, matched, ?_⟩
      · have : pre.length + 1 = (head :: pre).length := rfl
        omega
      · intro element member
        simp only [List.mem_cons] at member
        rcases member with same | member
        · subst element
          exact headMatch
        · exact preFails element member

-- Receiver mapping instances

theorem char_array_receiver_maps_regardless_of_nullability_instance :
    receiverNameOf "[C" true = some "CharArray" ∧
      receiverNameOf "[C" false = some "CharArray" := by
  native_decide

theorem reference_receivers_spell_nullability_instance :
    receiverNameOf "java/lang/CharSequence" false = some "CharSequence" ∧
      receiverNameOf "java/lang/CharSequence" true = some "CharSequence?" ∧
      receiverNameOf "java/lang/String" false = some "String" ∧
      receiverNameOf "java/lang/String" true = some "String?" := by
  native_decide

theorem other_receivers_reject_instance :
    receiverNameOf "java/lang/Integer" false = none ∧
      receiverNameOf "kotlin/text/Regex" false = none := by
  native_decide

-- Operation matching instances

private def trimCharsRow : Candidate :=
  ⟨"trim", "String", [⟨"C", true, false⟩]⟩

private def substringRow : Candidate :=
  ⟨"substring", "String", [⟨"I", false, false⟩, ⟨"I", false, true⟩]⟩

private def takeRow : Candidate :=
  ⟨"take", "String", [⟨"I", false, false⟩]⟩

/-- The variadic array tolerance: an already-spread `charArray` parameter
    matches the variadic `char` parameter exactly. -/
theorem variadic_array_tolerance_instance :
    exactMatch "trim" "String" ["[C"] trimCharsRow = true := by
  native_decide

/-- Without the array tolerance the bare element descriptor also matches,
    mirroring the production `actual == parameter.descriptor` disjunct. -/
theorem variadic_bare_element_matches_instance :
    exactMatch "trim" "String" ["C"] trimCharsRow = true := by
  native_decide

/-- Trailing-default tolerance: supplying only `startIndex` matches the
    two-parameter `substring` row because `endIndex` carries a fallback. -/
theorem trailing_default_tolerance_instance :
    defaultedMatch "substring" "String" ["I"] substringRow = true := by
  native_decide

/-- Supplying both parameters is an exact match instead, and the defaulted
    scan rejects it because the arity is not strictly smaller. -/
theorem full_arity_is_exact_not_defaulted_instance :
    exactMatch "substring" "String" ["I", "I"] substringRow = true ∧
      defaultedMatch "substring" "String" ["I", "I"] substringRow = false := by
  native_decide

/-- A row whose tail parameter lacks a fallback rejects trailing-default
    matching even when the prefix matches exactly. -/
theorem missing_fallback_rejects_defaulted_instance :
    defaultedMatch "take" "String" [] takeRow = false := by
  native_decide

-- Priority instances over a two-row table sharing one function name

private def takeDefaultedRow : Candidate :=
  ⟨"take", "String", [⟨"I", false, false⟩, ⟨"I", false, true⟩]⟩

private def priorityTable : List Candidate := [takeDefaultedRow, takeRow]

/-- Exact priority: the trailing-default scan would answer the first row,
    yet the exact `take` row at index 1 wins because the exact scan covers
    the whole table first. -/
theorem exact_beats_earlier_defaulted_instance :
    scanOperations (defaultedMatch "take" "String" ["I"]) priorityTable 0 = some 0 ∧
      selectOperation priorityTable "take" "String" ["I"] = some 1 := by
  native_decide

/-- Without any exact match in the table, the first trailing-default row
    answers in declaration order. -/
theorem defaulted_answers_without_exact_instance :
    selectOperation [takeDefaultedRow] "take" "String" ["I"] = some 0 := by
  native_decide

-- Priority theorems

/-- Exact match priority, fully general: whenever any exact match exists in
    the table, the selection is the first exact match in declaration order —
    never a trailing-default row, regardless of relative positions. -/
theorem select_operation_exact_priority
    (candidates : List Candidate) (name receiver : String) (actuals : List String) (result : Nat)
    (exactExists : ∃ candidate ∈ candidates, exactMatch name receiver actuals candidate = true)
    (selected : selectOperation candidates name receiver actuals = some result) :
    ∃ (pre : List Candidate) (post : List Candidate) (candidate : Candidate),
      candidates = pre ++ candidate :: post ∧
        pre.length = result ∧
        exactMatch name receiver actuals candidate = true ∧
        ∀ element ∈ pre, exactMatch name receiver actuals element = false := by
  have exactScan : scanOperations (exactMatch name receiver actuals) candidates 0 ≠ none :=
    scanOperations_some_exists (exactMatch name receiver actuals) candidates 0 exactExists
  unfold selectOperation at selected
  cases scanned : scanOperations (exactMatch name receiver actuals) candidates 0 with
  | none =>
    exact absurd scanned exactScan
  | some index =>
    simp only [scanned] at selected
    have indexIsResult : index = result := Option.some.inj selected
    rcases scanOperations_split (exactMatch name receiver actuals) candidates 0 index scanned with
      ⟨pre, post, candidate, split, indexEq, matched, preFails⟩
    exact ⟨pre, post, candidate, split, by omega, matched, preFails⟩

/-- Trailing-default selections only happen when no exact match exists
    anywhere in the table, and the chosen row is the first defaulted match
    in declaration order. -/
theorem select_operation_defaulted_only_without_exact
    (candidates : List Candidate) (name receiver : String) (actuals : List String) (result : Nat)
    (noExact : ∀ candidate ∈ candidates, exactMatch name receiver actuals candidate = false)
    (selected : selectOperation candidates name receiver actuals = some result) :
    ∃ (pre : List Candidate) (post : List Candidate) (candidate : Candidate),
      candidates = pre ++ candidate :: post ∧
        pre.length = result ∧
        defaultedMatch name receiver actuals candidate = true ∧
        (∀ element ∈ pre, defaultedMatch name receiver actuals element = false) ∧
        (candidate.parameters.drop actuals.length).all (fun parameter => parameter.hasFallback) = true := by
  unfold selectOperation at selected
  cases scanned : scanOperations (exactMatch name receiver actuals) candidates 0 with
  | some index =>
    rcases scanOperations_split (exactMatch name receiver actuals) candidates 0 index scanned with
      ⟨pre, post, candidate, split, _, matched, _⟩
    have member : candidate ∈ candidates := by
      rw [split]
      exact List.mem_append_right pre List.mem_cons_self
    have contra : exactMatch name receiver actuals candidate = false := noExact candidate member
    simp [contra] at matched
  | none =>
    simp only [scanned] at selected
    rcases scanOperations_split (defaultedMatch name receiver actuals) candidates 0 result selected with
      ⟨pre, post, candidate, split, indexEq, matched, preFails⟩
    have fallbacks : (candidate.parameters.drop actuals.length).all (fun parameter => parameter.hasFallback) = true := by
      unfold defaultedMatch at matched
      exact (Bool.and_eq_true_iff.mp matched).2
    exact ⟨pre, post, candidate, split, by omega, matched, preFails, fallbacks⟩

-- Library selection instances (declaration priority)

private def facadeFacts : LibraryFacts :=
  ⟨adaptationNone, true, true, false, false, "kotlin/text/StringsKt", "isBlank", false⟩

theorem char_iterator_adaptation_wins_instance :
    selectLibrary ⟨adaptationCharIteratorNext, false, false, true, true, "anywhere", "$init$", true⟩ = .charIteratorNext := by
  native_decide

theorem facade_gates_hold_instance :
    selectLibrary facadeFacts = .facade := by
  native_decide

theorem other_adaptation_rejects_instance :
    selectLibrary ⟨adaptationOther, true, true, false, false, "kotlin/text/StringsKt", "isBlank", false⟩ = .none := by
  native_decide

/-- Declaration priority: a library entry that fails its gates yields no
    target even when the operation scan would have matched — the scan is
    never reached. -/
theorem library_entry_never_scans_operations_instance :
    selectTarget (some ⟨adaptationOther, true, true, false, false, "kotlin/text/StringsKt", "isBlank", false⟩)
      ⟨some "<kswiftk-jvm>/text/Strings.kt", some "java/lang/String", false, "take", ["I"]⟩
      priorityTable = .none := by
  native_decide

theorem full_operation_selection_instance :
    selectTarget none
      ⟨some "<kswiftk-jvm>/text/Strings.kt", some "java/lang/String", false, "take", ["I"]⟩
      priorityTable = .operation 1 := by
  native_decide

theorem foreign_source_rejects_instance :
    selectTarget none
      ⟨some "src/main/kotlin/App.kt", some "java/lang/String", false, "take", ["I"]⟩
      priorityTable = .none := by
  native_decide

end ParserProofs.TextReferenceSelection
