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
  induction candidates <;> grind [scanOperations]

/-- A successful scan means some element of the list satisfies the predicate. -/
theorem scanOperations_some_exists (pred : Candidate → Bool) :
    ∀ (candidates : List Candidate) (start : Nat),
      (∃ candidate ∈ candidates, pred candidate = true) →
        scanOperations pred candidates start ≠ none := by
  intro candidates
  induction candidates <;> grind [scanOperations]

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
  | nil => grind [scanOperations]
  | cons head tail ih =>
    intro start result scan
    cases headMatch : pred head with
    | true =>
      have : result = start := by grind [scanOperations]
      exact ⟨[], tail, head, by grind⟩
    | false =>
      have tailScan : scanOperations pred tail (start + 1) = some result := by
        grind [scanOperations]
      rcases ih (start + 1) result tailScan with ⟨pre, post, candidate, h⟩
      exact ⟨head :: pre, post, candidate, by grind⟩

theorem char_array_receiver_maps_regardless_of_nullability (isNullable : Bool) :
    receiverNameOf "[C" isNullable = some "CharArray" := by
  simp [receiverNameOf]

theorem reference_receivers_spell_nullability (isNullable : Bool) :
    receiverNameOf "java/lang/CharSequence" isNullable =
      some (if isNullable then "CharSequence?" else "CharSequence") ∧
    receiverNameOf "java/lang/String" isNullable =
      some (if isNullable then "String?" else "String") := by
  cases isNullable <;> simp [receiverNameOf]

theorem other_receivers_reject (referenceName : String) (isNullable : Bool)
    (hCharArray : referenceName ≠ "[C")
    (hCharSeq : referenceName ≠ "java/lang/CharSequence")
    (hString : referenceName ≠ "java/lang/String") :
    receiverNameOf referenceName isNullable = none := by
  simp [receiverNameOf, hCharArray, hCharSeq, hString]

theorem variadic_array_tolerance (descriptor : String) (hasFallback : Bool) :
    exactParameterMatch ("[" ++ descriptor) ⟨descriptor, true, hasFallback⟩ = true := by
  simp [exactParameterMatch]

theorem variadic_bare_element_matches (descriptor : String) (variadic hasFallback : Bool) :
    exactParameterMatch descriptor ⟨descriptor, variadic, hasFallback⟩ = true := by
  simp [exactParameterMatch]

theorem trailing_default_tolerance
    (name receiver : String) (actuals : List String) (params : List CandidateParameter)
    (hArity : params.length > actuals.length)
    (hPrefix : ∀ pair ∈ actuals.zip params, pair.1 = pair.2.descriptor ∧ pair.2.variadic = false)
    (hTail : ∀ parameter ∈ params.drop actuals.length, parameter.hasFallback = true) :
    defaultedMatch name receiver actuals ⟨name, receiver, params⟩ = true := by
  simp only [defaultedMatch, beq_self_eq_true, Bool.true_and, hArity, decide_true,
    Bool.and_eq_true, List.all_eq_true, beq_iff_eq, Bool.not_eq_true']
  exact ⟨hPrefix, hTail⟩

theorem full_arity_is_not_defaulted
    (name receiver : String) (actuals : List String) (candidate : Candidate)
    (hArity : candidate.parameters.length ≤ actuals.length) :
    defaultedMatch name receiver actuals candidate = false := by
  have hNotGt : ¬ (candidate.parameters.length > actuals.length) := Nat.not_lt.mpr hArity
  simp [defaultedMatch, hNotGt]

theorem missing_fallback_rejects_defaulted
    (name receiver : String) (actuals : List String) (candidate : Candidate)
    (parameter : CandidateParameter)
    (hTail : parameter ∈ candidate.parameters.drop actuals.length)
    (hNoFallback : parameter.hasFallback = false) :
    defaultedMatch name receiver actuals candidate = false := by
  have hNotAll : (candidate.parameters.drop actuals.length).all (fun p => p.hasFallback) = false := by
    cases hAll : (candidate.parameters.drop actuals.length).all (fun p => p.hasFallback) with
    | false => rfl
    | true =>
      have hTrue := (List.all_eq_true.mp hAll) parameter hTail
      rw [hNoFallback] at hTrue
      contradiction
  simp [defaultedMatch, hNotAll]

private theorem scanOperations_append_first (pred : Candidate → Bool)
    (pre post : List Candidate) (candidate : Candidate) (start : Nat)
    (hPre : ∀ c ∈ pre, pred c = false)
    (hHit : pred candidate = true) :
    scanOperations pred (pre ++ candidate :: post) start = some (start + pre.length) := by
  induction pre generalizing start with
  | nil => simp [scanOperations, hHit]
  | cons head tail ih =>
    have hHead : pred head = false := hPre head (by simp)
    have hTail : ∀ c ∈ tail, pred c = false := fun c hc => hPre c (by simp [hc])
    simp [scanOperations, hHead, ih (start + 1) hTail, Nat.add_assoc, Nat.add_comm 1]

theorem exact_beats_earlier_defaulted
    (pre post : List Candidate) (candidate : Candidate)
    (name receiver : String) (actuals : List String)
    (hNoEarlierExact : ∀ c ∈ pre, exactMatch name receiver actuals c = false)
    (hExact : exactMatch name receiver actuals candidate = true) :
    selectOperation (pre ++ candidate :: post) name receiver actuals = some pre.length := by
  unfold selectOperation
  rw [scanOperations_append_first (exactMatch name receiver actuals) pre post candidate 0
    hNoEarlierExact hExact]
  simp

theorem defaulted_answers_without_exact
    (pre post : List Candidate) (candidate : Candidate)
    (name receiver : String) (actuals : List String)
    (hNoExact : ∀ c ∈ pre ++ candidate :: post, exactMatch name receiver actuals c = false)
    (hNoEarlierDef : ∀ c ∈ pre, defaultedMatch name receiver actuals c = false)
    (hDef : defaultedMatch name receiver actuals candidate = true) :
    selectOperation (pre ++ candidate :: post) name receiver actuals = some pre.length := by
  have hExactNone : scanOperations (exactMatch name receiver actuals) (pre ++ candidate :: post) 0 = none := by
    cases hScan : scanOperations (exactMatch name receiver actuals) (pre ++ candidate :: post) 0 with
    | none => rfl
    | some idx =>
      rcases scanOperations_split (exactMatch name receiver actuals) (pre ++ candidate :: post) 0 idx hScan with
        ⟨p, q, c, hEq, _, hTrue, _⟩
      have hMem : c ∈ pre ++ candidate :: post := by rw [hEq]; simp
      have hFalse := hNoExact c hMem
      rw [hFalse] at hTrue
      contradiction
  unfold selectOperation
  rw [hExactNone, scanOperations_append_first (defaultedMatch name receiver actuals) pre post candidate 0
    hNoEarlierDef hDef]
  simp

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
  have exactScan := scanOperations_some_exists (exactMatch name receiver actuals) candidates 0 exactExists
  have h : scanOperations (exactMatch name receiver actuals) candidates 0 = some result := by
    grind [selectOperation]
  simpa using scanOperations_split (exactMatch name receiver actuals) candidates 0 result h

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
  have h : scanOperations (defaultedMatch name receiver actuals) candidates 0 = some result := by
    cases scanned : scanOperations (exactMatch name receiver actuals) candidates 0 with
    | none => grind [selectOperation]
    | some index =>
      obtain ⟨pre, post, candidate, h⟩ :=
        scanOperations_split (exactMatch name receiver actuals) candidates 0 index scanned
      grind
  obtain ⟨pre, post, candidate, h⟩ :=
    scanOperations_split (defaultedMatch name receiver actuals) candidates 0 result h
  exact ⟨pre, post, candidate, by grind [defaultedMatch]⟩

theorem char_iterator_adaptation_wins (facts : LibraryFacts)
    (hAdapt : facts.adaptation = adaptationCharIteratorNext) :
    selectLibrary facts = .charIteratorNext := by
  simp [selectLibrary, hAdapt]

theorem facade_gates_hold (facts : LibraryFacts)
    (hAdapt : facts.adaptation = adaptationNone)
    (hExt : facts.hasExtensionReceiver = true)
    (hStatic : facts.methodIsStatic = true)
    (hNotCtor : facts.methodIsConstructor = false)
    (hNotSuspend : facts.methodIsSuspend = false)
    (hOwner : textOwnerPrefix.isPrefixOf facts.owner = true)
    (hNoDollar : facts.name.contains '$' = false)
    (hNoVararg : facts.anyVarargDeclarations = false) :
    selectLibrary facts = .facade := by
  simp [selectLibrary, hAdapt, adaptationNone, adaptationCharIteratorNext,
    hExt, hStatic, hNotCtor, hNotSuspend, hOwner, hNoDollar, hNoVararg]

theorem other_adaptation_rejects (facts : LibraryFacts)
    (hNotCharIter : facts.adaptation ≠ adaptationCharIteratorNext)
    (hNotNone : facts.adaptation ≠ adaptationNone) :
    selectLibrary facts = .none := by
  simp [selectLibrary, hNotCharIter, hNotNone]

theorem library_entry_never_scans_operations
    (facts : LibraryFacts) (query : Query) (candidates : List Candidate) :
    selectTarget (some facts) query candidates = selectLibrary facts := rfl

theorem full_operation_selection
    (query : Query) (path referenceName receiver : String)
    (candidates : List Candidate) (index : Nat)
    (hSource : query.sourcePath = some path)
    (hPrefix : textSourcePrefix.isPrefixOf path = true)
    (hRef : query.receiverReferenceName = some referenceName)
    (hRecv : receiverNameOf referenceName query.receiverIsNullable = some receiver)
    (hOp : selectOperation candidates query.functionName receiver query.parameterDescriptors = some index) :
    selectTarget none query candidates = .operation index := by
  simp [selectTarget, hSource, hPrefix, hRef, hRecv, hOp]

theorem foreign_source_rejects
    (query : Query) (path : String) (candidates : List Candidate)
    (hSource : query.sourcePath = some path)
    (hNotPrefix : textSourcePrefix.isPrefixOf path = false) :
    selectTarget none query candidates = .none := by
  simp [selectTarget, hSource, hNotPrefix]

end ParserProofs.TextReferenceSelection
