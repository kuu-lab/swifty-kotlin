set_option warningAsError true

/-
Callable-reference text operation selection for the JVM backend.

This module is the Lean source of truth for the target selection formerly
hardcoded in `JVMTextReferences.textReferenceTarget` (Swift). The selection
mirrors the production ordering contract:

  1. Declarations win first: a text library entry is resolved before any
     operation scan, choosing the `charIteratorNext` or verified Regex extension adaptation, or
     the facade shape, and never falling through to the operation scan.
  2. Without a library entry, only catalog-owned declarations explicitly
     eligible for text operations participate, the receiver reference name must map to one of the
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
    1 = `charIteratorNext`, 2 = unsupported, 3 = verified Regex extension. -/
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

/-- The non-library query: catalog declaration eligibility, receiver identity, the
    referenced function name, and the descriptors of the supplied value
    parameters in order. -/
structure Query where
  isTextOperationEligible : Bool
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
  | regexExtension
  deriving Repr, DecidableEq

def adaptationNone := 0
def adaptationCharIteratorNext := 1
def adaptationOther := 2
def adaptationRegexExtension := 3

def textOwnerPrefix := "kotlin/text/"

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
  else if facts.adaptation == adaptationRegexExtension &&
      facts.hasExtensionReceiver &&
      facts.methodIsStatic &&
      !facts.methodIsConstructor &&
      !facts.methodIsSuspend &&
      facts.owner == "kotlin/text/StringsKt" &&
      !(facts.name.contains '$') &&
      !facts.anyVarargDeclarations then
    .regexExtension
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

/-- Operation selection: the exact scan covers the whole table before the
    trailing-default scan starts, so an exact match anywhere outranks every
    defaulted candidate. -/
def selectOperation (candidates : List Candidate) (name receiver : String) (actuals : List String) : Option Nat :=
  candidates.findIdx? (exactMatch name receiver actuals) <|>
    candidates.findIdx? (defaultedMatch name receiver actuals)

/-- Full target selection: library entries first, otherwise the text-source
    gate, receiver mapping, and the ordered operation scan. -/
def selectTarget (libraryEntry : Option LibraryFacts) (query : Query) (candidates : List Candidate) : Target :=
  match libraryEntry with
  | some facts => selectLibrary facts
  | none =>
    if !query.isTextOperationEligible then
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

/-- A successful scan splits the list into a non-matching prefix, the first
    match at the scanned index, and an unexamined suffix. -/
private theorem findIdx_split (pred : Candidate → Bool)
    (candidates : List Candidate) (result : Nat)
    (scan : candidates.findIdx? pred = some result) :
    ∃ (pre : List Candidate) (post : List Candidate) (candidate : Candidate),
      candidates = pre ++ candidate :: post ∧
        pre.length = result ∧
        pred candidate = true ∧
        ∀ element ∈ pre, pred element = false := by
  obtain ⟨bound, hit, prior⟩ := List.findIdx?_eq_some_iff_getElem.mp scan
  refine ⟨candidates.take result, candidates.drop (result + 1), candidates[result], ?_, ?_, hit, ?_⟩
  · rw [← List.drop_eq_getElem_cons bound, List.take_append_drop]
  · simp [Nat.min_eq_left (Nat.le_of_lt bound)]
  · intro element member
    obtain ⟨j, hj, eq⟩ := List.mem_iff_getElem.mp member
    have lt : j < result := by simpa [List.length_take, Nat.min_eq_left (Nat.le_of_lt bound)] using hj
    simpa [← eq, List.getElem_take] using prior j lt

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

private theorem findIdx_append_first (pred : Candidate → Bool)
    (pre post : List Candidate) (candidate : Candidate)
    (hPre : ∀ c ∈ pre, pred c = false)
    (hHit : pred candidate = true) :
    (pre ++ candidate :: post).findIdx? pred = some pre.length := by
  rw [List.findIdx?_append, List.findIdx?_eq_none_iff.mpr hPre, List.findIdx?_cons]
  simp [hHit]

theorem exact_beats_earlier_defaulted
    (pre post : List Candidate) (candidate : Candidate)
    (name receiver : String) (actuals : List String)
    (hNoEarlierExact : ∀ c ∈ pre, exactMatch name receiver actuals c = false)
    (hExact : exactMatch name receiver actuals candidate = true) :
    selectOperation (pre ++ candidate :: post) name receiver actuals = some pre.length := by
  unfold selectOperation
  rw [findIdx_append_first (exactMatch name receiver actuals) pre post candidate
    hNoEarlierExact hExact]
  simp

theorem defaulted_answers_without_exact
    (pre post : List Candidate) (candidate : Candidate)
    (name receiver : String) (actuals : List String)
    (hNoExact : ∀ c ∈ pre ++ candidate :: post, exactMatch name receiver actuals c = false)
    (hNoEarlierDef : ∀ c ∈ pre, defaultedMatch name receiver actuals c = false)
    (hDef : defaultedMatch name receiver actuals candidate = true) :
    selectOperation (pre ++ candidate :: post) name receiver actuals = some pre.length := by
  unfold selectOperation
  rw [List.findIdx?_eq_none_iff.mpr hNoExact,
    findIdx_append_first (defaultedMatch name receiver actuals) pre post candidate hNoEarlierDef hDef]
  rfl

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
  have exactScan := List.findIdx?_eq_some_of_exists exactExists
  have h : candidates.findIdx? (exactMatch name receiver actuals) = some result := by
    have eq : candidates.findIdx (exactMatch name receiver actuals) = result := by
      simpa [selectOperation, exactScan] using selected
    simpa [eq] using exactScan
  exact findIdx_split (exactMatch name receiver actuals) candidates result h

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
  have h : candidates.findIdx? (defaultedMatch name receiver actuals) = some result := by
    simpa [selectOperation, List.findIdx?_eq_none_iff.mpr noExact] using selected
  obtain ⟨pre, post, candidate, h⟩ :=
    findIdx_split (defaultedMatch name receiver actuals) candidates result h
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
    (hNotNone : facts.adaptation ≠ adaptationNone)
    (hNotRegex : facts.adaptation ≠ adaptationRegexExtension) :
    selectLibrary facts = .none := by
  simp [selectLibrary, hNotCharIter, hNotNone, hNotRegex]

theorem regex_extension_gates_hold (facts : LibraryFacts)
    (hAdapt : facts.adaptation = adaptationRegexExtension)
    (hExt : facts.hasExtensionReceiver = true)
    (hStatic : facts.methodIsStatic = true)
    (hNotCtor : facts.methodIsConstructor = false)
    (hNotSuspend : facts.methodIsSuspend = false)
    (hOwner : facts.owner = "kotlin/text/StringsKt")
    (hNoDollar : facts.name.contains '$' = false)
    (hNoVararg : facts.anyVarargDeclarations = false) :
    selectLibrary facts = .regexExtension := by
  simp [selectLibrary, hAdapt, adaptationRegexExtension, adaptationNone,
    adaptationCharIteratorNext, hExt, hStatic, hNotCtor, hNotSuspend,
    hOwner, hNoDollar, hNoVararg]

theorem library_entry_never_scans_operations
    (facts : LibraryFacts) (query : Query) (candidates : List Candidate) :
    selectTarget (some facts) query candidates = selectLibrary facts := rfl

theorem full_operation_selection
    (query : Query) (referenceName receiver : String)
    (candidates : List Candidate) (index : Nat)
    (hSource : query.isTextOperationEligible = true)
    (hRef : query.receiverReferenceName = some referenceName)
    (hRecv : receiverNameOf referenceName query.receiverIsNullable = some receiver)
    (hOp : selectOperation candidates query.functionName receiver query.parameterDescriptors = some index) :
    selectTarget none query candidates = .operation index := by
  simp [selectTarget, hSource, hRef, hRecv, hOp]

theorem foreign_source_rejects
    (query : Query) (candidates : List Candidate)
    (hSource : query.isTextOperationEligible = false) :
    selectTarget none query candidates = .none := by
  simp [selectTarget, hSource]

end ParserProofs.TextReferenceSelection
