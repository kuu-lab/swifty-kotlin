import ParserProofs.NativeLinker
import ParserProofs.TypeSAMSubtype

set_option warningAsError true

/- Consolidated LookupImport modules. Declarations remain in their original namespaces. -/

namespace ParserProofs

inductive RouteKind where
  | missingDefault
  | varargSpread
  | varargArray
  | direct
  | unfilled
  deriving DecidableEq, Repr

def inputsFor (targetOf : Nat → Option Nat) (inputCount param : Nat) : List Nat :=
  (List.range inputCount).filter fun input => targetOf input == some param

def routeParam (targetOf : Nat → Option Nat) (inputCount : Nat)
    (hasDefaultAt isVarargAt : Nat → Bool) (param : Nat) : RouteKind :=
  match inputsFor targetOf inputCount param with
  | [] => if hasDefaultAt param then .missingDefault else if isVarargAt param then .varargSpread else .unfilled
  | [_] => if isVarargAt param then .varargArray else .direct
  | _ => if isVarargAt param then .varargSpread else .unfilled

theorem inputs_for_covers_input_once
    (targetOf : Nat → Option Nat) (inputCount input : Nat) (target : Nat)
    (h : targetOf input = some target) (hrange : input < inputCount) :
    input ∈ inputsFor targetOf inputCount target := by
  unfold inputsFor
  simp only [List.mem_filter, List.mem_range, beq_iff_eq]
  exact ⟨hrange, h⟩

theorem inputs_for_only_mapped
    (targetOf : Nat → Option Nat) (inputCount input target : Nat)
    (h : input ∈ inputsFor targetOf inputCount target) :
    targetOf input = some target := by
  unfold inputsFor at h
  simp only [List.mem_filter, List.mem_range, beq_iff_eq] at h
  exact h.2

end ParserProofs

set_option warningAsError true

/- Adapted callable-reference target and capture selection for the JVM
   backend. When a Kotlin callable reference needs argument adaptation
   (defaults, varargs, reordering), the compiler picks one target method in a
   fixed priority order — source methods, then the restricted
   java/util/Map.putIfAbsent collection substitute, then foreign classpath
   imports, then text library methods — and decides which receiver captures
   the adapter closure needs. The proofs pin the priority order, the
   member/extension/inner-constructor capture shapes, and the missing-target
   diagnostic condition. -/

namespace ParserProofs.AdaptedReferenceTarget

/-- Facts about one target-method candidate, extracted on the Swift side from
    the program and import tables. `ownerIsInner` answers whether the class
    owning the method is an inner class; it is only consulted for
    constructors. -/
structure Candidate where
  present : Bool
  isConstructor : Bool
  isStatic : Bool
  ownerIsInner : Bool
  deriving Repr, DecidableEq

/-- The candidate facts seen when no target method is selected: every flag is
    negative, mirroring Swift's optional-chaining defaults on a nil method. -/
def absentCandidate : Candidate := ⟨false, false, false, false⟩

/-- Which target method an adapted reference uses. The collection candidate
    is restricted to java/util/Map.putIfAbsent before it reaches this
    decision; `none` means only a plain function reference (or nothing) is
    available. -/
inductive TargetKind where
  | none
  | source
  | collectionMap
  | foreign
  | text
  deriving Repr, DecidableEq

/-- Semantic facts feeding the target and capture decision. -/
structure Facts where
  source : Candidate
  collection : Candidate
  collectionSupported : Bool
  foreign : Candidate
  text : Candidate
  hasReference : Bool
  extensionInProgram : Bool
  extensionInImports : Bool
  textExtensionReceiver : Bool
  unbound : Bool
  deriving Repr, DecidableEq

/-- Target method selection over plain presence bits, in production priority
    order: source first, then the restricted collection substitute, then
    foreign imports, then text library methods. -/
def selectTargetBits (sourcePresent collectionEligible foreignPresent textPresent : Bool) :
    TargetKind :=
  match sourcePresent with
  | true => .source
  | false =>
    match collectionEligible with
    | true => .collectionMap
    | false =>
      match foreignPresent with
      | true => .foreign
      | false =>
        match textPresent with
        | true => .text
        | false => .none

/-- Target method selection for one facts row. The collection candidate is
    eligible only when it is the supported java/util/Map.putIfAbsent
    substitute. -/
def selectTarget (facts : Facts) : TargetKind :=
  selectTargetBits facts.source.present
    (facts.collection.present && facts.collectionSupported)
    facts.foreign.present facts.text.present

/-- The candidate backing one selected target kind. -/
def candidateFor (facts : Facts) : TargetKind → Candidate
  | .source => facts.source
  | .collectionMap => facts.collection
  | .foreign => facts.foreign
  | .text => facts.text
  | .none => absentCandidate

/-- Constructor classification: the selected method is a present `<init>`. -/
def constructorFlag (present isConstructor : Bool) : Bool :=
  present && isConstructor

/-- Member classification: a present non-static non-constructor method.
    Static imports and constructors never receive a member receiver. -/
def memberFlag (present isStatic constructor : Bool) : Bool :=
  present && !isStatic && !constructor

/-- Inner-constructor classification: constructors of inner classes capture
    the enclosing instance. -/
def innerConstructorFlag (constructor ownerIsInner : Bool) : Bool :=
  constructor && ownerIsInner

/-- An extension member is visible through the program's own extension table,
    the imported classpath extension table, or a text library entry with an
    extension receiver. -/
def extensionMemberOf (facts : Facts) : Bool :=
  facts.extensionInProgram || facts.extensionInImports || facts.textExtensionReceiver

/-- Bound-receiver capture: needed unless the reference is unbound or the
    target shape uses no receiver at all (no member, no extension receiver,
    no enclosing instance). -/
def boundFlag (unbound member extensionMember innerConstructor : Bool) : Bool :=
  !unbound && (member || extensionMember || innerConstructor)

/-- Dispatch-receiver capture: only member extensions carry both a bound
    receiver and a separate dispatch receiver. -/
def dispatchFlag (member extensionMember : Bool) : Bool :=
  member && extensionMember

/-- The full adapted-reference capture plan: the target kind, the derived
    constructor/member/extension/inner-constructor classifications, the two
    capture decisions, and the missing-target diagnostic condition. -/
structure Plan where
  target : TargetKind
  constructor : Bool
  member : Bool
  extensionMember : Bool
  innerConstructor : Bool
  needsBound : Bool
  needsDispatch : Bool
  missingTarget : Bool
  deriving Repr, DecidableEq

/-- The capture plan, mirroring the production decisions. The target is
    missing — and compilation must fail — exactly when no candidate method
    and no plain function reference exists. -/
def plan (facts : Facts) : Plan :=
  let candidate := candidateFor facts (selectTarget facts)
  let constructor := constructorFlag candidate.present candidate.isConstructor
  let member := memberFlag candidate.present candidate.isStatic constructor
  let innerConstructor := innerConstructorFlag constructor candidate.ownerIsInner
  let extensionMember := extensionMemberOf facts
  { target := selectTarget facts
    constructor := constructor
    member := member
    extensionMember := extensionMember
    innerConstructor := innerConstructor
    needsBound := boundFlag facts.unbound member extensionMember innerConstructor
    needsDispatch := dispatchFlag member extensionMember
    missingTarget := (selectTarget facts == TargetKind.none) && !facts.hasReference }

/- Priority-order theorems: each is a definitional reduction over the
   presence bits. -/

theorem source_beats_everything (collectionEligible foreignPresent textPresent : Bool) :
    selectTargetBits true collectionEligible foreignPresent textPresent = .source := rfl

theorem collection_second (foreignPresent textPresent : Bool) :
    selectTargetBits false true foreignPresent textPresent = .collectionMap := rfl

theorem foreign_third (textPresent : Bool) :
    selectTargetBits false false true textPresent = .foreign := rfl

theorem text_last :
    selectTargetBits false false false true = .text := rfl

theorem nothing_selected :
    selectTargetBits false false false false = .none := rfl

theorem source_present_wins (facts : Facts) (h : facts.source.present = true) :
    selectTarget facts = .source := by
  rw [selectTarget, h]
  rfl

theorem unsupported_collection_is_skipped (facts : Facts)
    (hsource : facts.source.present = false)
    (hforeign : facts.foreign.present = true)
    (hsupported : facts.collectionSupported = false) :
    selectTarget facts = .foreign := by
  rw [selectTarget, hsource, hsupported, Bool.and_false, hforeign]
  rfl

/- Capture-shape algebra over plain booleans, proved by finite case
   splitting. -/

theorem member_excludes_constructor (present isStatic isConstructor : Bool)
    (h : memberFlag present isStatic (constructorFlag present isConstructor) = true) :
    constructorFlag present isConstructor = false := by
  cases present <;> cases isStatic <;> cases isConstructor <;> simp_all [memberFlag, constructorFlag]

theorem member_is_never_static (present isStatic constructor : Bool)
    (h : memberFlag present isStatic constructor = true) :
    isStatic = false ∧ present = true := by
  cases present <;> cases isStatic <;> cases constructor <;> simp_all [memberFlag]

theorem dispatch_needs_member_and_extension (member extensionMember : Bool) :
    dispatchFlag member extensionMember = true → member = true ∧ extensionMember = true := by
  cases member <;> cases extensionMember <;> simp_all [dispatchFlag]

theorem unbound_binds_nothing (member extensionMember innerConstructor : Bool) :
    boundFlag true member extensionMember innerConstructor = false := by
  cases member <;> cases extensionMember <;> cases innerConstructor <;> rfl

theorem bound_needs_some_receiver_shape (unbound member extensionMember innerConstructor : Bool)
    (h : boundFlag unbound member extensionMember innerConstructor = true) :
    unbound = false ∧ (member = true ∨ extensionMember = true ∨ innerConstructor = true) := by
  cases unbound <;> cases member <;> cases extensionMember <;> cases innerConstructor <;>
    simp_all [boundFlag]

theorem inner_constructor_is_constructor (constructor ownerIsInner : Bool)
    (h : innerConstructorFlag constructor ownerIsInner = true) :
    constructor = true := by
  cases constructor <;> cases ownerIsInner <;> simp_all [innerConstructorFlag]

theorem missing_target_exact (facts : Facts) :
    (plan facts).missingTarget = true ↔
      selectTarget facts = .none ∧ facts.hasReference = false := by
  cases ht : selectTarget facts <;>
    cases href : facts.hasReference <;>
      simp [plan, ht, href]

/- Production capture shapes, pinned as decidable instances over the full
   facts row. -/

def sourceMemberFacts (unbound : Bool) : Facts :=
  ⟨⟨true, false, false, false⟩, ⟨false, false, false, false⟩, false,
    ⟨false, false, false, false⟩, ⟨false, false, false, false⟩,
    false, false, false, false, unbound⟩

/-- A plain source member method captures only the bound receiver. -/
theorem source_member_captures_bound_only :
    (plan (sourceMemberFacts false)).needsBound = true
    ∧ (plan (sourceMemberFacts false)).needsDispatch = false
    ∧ (plan (sourceMemberFacts false)).target = .source := by
  decide

/-- An unbound reference to the same member captures nothing. -/
theorem unbound_source_member_captures_nothing :
    (plan (sourceMemberFacts true)).needsBound = false
    ∧ (plan (sourceMemberFacts true)).needsDispatch = false := by
  decide

/-- A member extension captures both the bound receiver and the dispatch
    receiver. -/
theorem member_extension_captures_both_receivers :
    let facts : Facts := ⟨⟨true, false, false, false⟩, ⟨false, false, false, false⟩, false,
      ⟨false, false, false, false⟩, ⟨false, false, false, false⟩,
      false, true, false, false, false⟩
    (plan facts).needsBound = true
    ∧ (plan facts).needsDispatch = true
    ∧ (plan facts).member = true
    ∧ (plan facts).extensionMember = true := by
  decide

theorem inner_constructor_captures_enclosing
    (hasReference : Bool) :
    let facts : Facts := ⟨⟨true, true, false, true⟩, ⟨false, false, false, false⟩, false,
      ⟨false, false, false, false⟩, ⟨false, false, false, false⟩,
      false, false, false, hasReference, false⟩
    (plan facts).innerConstructor = true
    ∧ (plan facts).needsBound = true
    ∧ (plan facts).needsDispatch = false := by
  cases hasReference <;> decide

/-- A static or top-level target captures no receiver at all. -/
theorem static_target_captures_nothing :
    let facts : Facts := ⟨⟨true, false, true, false⟩, ⟨false, false, false, false⟩, false,
      ⟨false, false, false, false⟩, ⟨false, false, false, false⟩,
      false, false, false, false, false⟩
    (plan facts).needsBound = false
    ∧ (plan facts).needsDispatch = false
    ∧ (plan facts).member = false := by
  decide

/-- The restricted collection substitute wins over foreign and text
    candidates but loses to source methods. -/
theorem collection_beats_foreign_and_text_only :
    let base : Facts := ⟨⟨false, false, false, false⟩, ⟨true, false, false, false⟩, true,
      ⟨true, false, false, false⟩, ⟨true, false, false, false⟩,
      false, false, false, false, false⟩
    selectTarget base = .collectionMap
    ∧ selectTarget { base with source := ⟨true, false, false, false⟩ } = .source
    ∧ selectTarget { base with collectionSupported := false } = .foreign := by
  decide

/-- The missing-target diagnostic fires exactly when no method and no plain
    reference resolves. -/
theorem missing_target_exactly_when_nothing_resolves :
    let empty : Facts := ⟨⟨false, false, false, false⟩, ⟨false, false, false, false⟩, false,
      ⟨false, false, false, false⟩, ⟨false, false, false, false⟩,
      false, false, false, false, false⟩
    (plan empty).missingTarget = true
    ∧ (plan { empty with hasReference := true }).missingTarget = false
    ∧ (plan { empty with text := ⟨true, false, true, false⟩ }).missingTarget = false := by
  decide

/-- A text-library extension member is an extension even when neither the
    program nor the classpath import marks the symbol as an extension. -/
theorem text_extension_receiver_counts_as_extension :
    let facts : Facts := ⟨⟨false, false, false, false⟩, ⟨false, false, false, false⟩, false,
      ⟨false, false, false, false⟩, ⟨true, false, false, false⟩,
      false, false, false, true, false⟩
    (plan facts).extensionMember = true
    ∧ (plan facts).needsBound = true
    ∧ (plan facts).target = .text := by
  decide

end ParserProofs.AdaptedReferenceTarget

namespace ParserProofs.ClassifierLookup

inductive ScopeKind where
  | ordinary
  | file
  | explicitImport
  | defaultImport
  | starImport
  deriving BEq

inductive Winner where
  | none
  | current
  | file
  | builtin
  | starImport
  | defaultImport
  deriving Inhabited

inductive Action where
  | skip
  | finish
  | saveFile
  | saveStar
  | splitDefaults

structure Search where
  reachedFile : Bool := false
  hasFile : Bool := false
  hasBuiltin : Bool := false
  hasStar : Bool := false
  hasDefaults : Bool := false

def Search.observe (search : Search) (kind : ScopeKind) : Search :=
  if kind == .file then { search with reachedFile := true } else search

def Search.onMatch (search : Search) (kind : ScopeKind) : Action :=
  if !search.reachedFile then .finish
  else match kind with
    | .explicitImport => .finish
    | .defaultImport => if search.hasDefaults then .skip else .splitDefaults
    | .starImport => if search.hasStar then .skip else .saveStar
    | .file | .ordinary => if search.hasFile then .skip else .saveFile

def Search.winner (search : Search) : Winner :=
  if search.hasFile then .file
  else if search.hasBuiltin then .builtin
  else if search.hasStar then .starImport
  else if search.hasDefaults then .defaultImport
  else .none

structure Lookup where
  next : BaseIO (Option (ScopeKind × Bool))
  saveFile : BaseIO Unit
  saveStar : BaseIO Unit
  splitDefaults : BaseIO Bool

def select (lookup : Lookup) : BaseIO Winner := do
  let mut search : Search := {}
  repeat
    let some (kind, hasMatches) ← lookup.next | break
    search := search.observe kind
    unless hasMatches do continue
    match search.onMatch kind with
    | .skip => pure ()
    | .finish => return .current
    | .saveFile =>
      lookup.saveFile
      search := { search with hasFile := true }
    | .saveStar =>
      lookup.saveStar
      search := { search with hasStar := true }
    | .splitDefaults =>
      let hasBuiltin ← lookup.splitDefaults
      search := { search with hasBuiltin, hasDefaults := true }
  return search.winner

theorem file_marks_boundary (search : Search) : (search.observe .file).reachedFile = true := rfl

theorem local_match_stops (search : Search) (kind : ScopeKind) (localScope : search.reachedFile = false) :
    search.onMatch kind = .finish := by
  simp [Search.onMatch, localScope]

theorem explicit_import_match_stops (search : Search) :
    search.onMatch .explicitImport = .finish := by
  cases search.reachedFile <;> simp_all [Search.onMatch]

theorem only_first_matching_defaults_split (search : Search)
    (file : search.reachedFile = true) (saved : search.hasDefaults = true) :
    search.onMatch .defaultImport = .skip := by
  simp [Search.onMatch, file, saved]

theorem file_precedes_import_fallbacks (search : Search) (file : search.hasFile = true) :
    search.winner = .file := by
  simp [Search.winner, file]

theorem builtin_precedes_star (search : Search)
    (file : search.hasFile = false) (builtin : search.hasBuiltin = true) :
    search.winner = .builtin := by
  simp [Search.winner, file, builtin]

theorem star_precedes_ordinary_defaults (search : Search)
    (file : search.hasFile = false) (builtin : search.hasBuiltin = false) (star : search.hasStar = true) :
    search.winner = .starImport := by
  simp [Search.winner, file, builtin, star]

end ParserProofs.ClassifierLookup

set_option warningAsError true

namespace ParserProofs.ExplicitImportTier

/-- Interned-name and path components are compared only for equality, so the
core selection model represents them as abstract naturals. The runtime bridge
carries the compiler's interned numeric IDs without inspecting spellings. -/
structure ImportFact where
  path : List Nat
  aliasName : Option Nat
  isWildcard : Bool
  deriving Repr, DecidableEq

structure CandidateFact where
  fqName : List Nat
  isTopLevelNonExtensionFunction : Bool
  functionalLiteralFit : Bool
  probeViable : Bool
  deriving Repr, DecidableEq

structure Facts where
  packagePath : List Nat
  calleeName : Option Nat
  hasApplicableImplicitMembers : Bool
  hasFunctionalLiteralArgs : Bool
  imports : List ImportFact
  candidates : List CandidateFact
  deriving Repr, DecidableEq

inductive SelectionPhase where
  | structural
  | applicability
  | final
  deriving Repr, DecidableEq

def effectiveImportName (importFact : ImportFact) : Option Nat :=
  match importFact.aliasName with
  | some name => some name
  | none => importFact.path.getLast?

/-- Only a non-wildcard import whose exposed name is the callee participates in
the explicit-import tier. In particular, a wildcard import never creates this
priority tier even when its package contains a matching declaration. -/
def contributesPath (importFact : ImportFact) (calleeName : Nat) : Bool :=
  if importFact.isWildcard then
    false
  else
    match effectiveImportName importFact with
    | some name => name == calleeName
    | none => false

def explicitImportPaths (imports : List ImportFact) (calleeName : Nat) : List (List Nat) :=
  imports.filterMap fun importFact =>
    if contributesPath importFact calleeName then some importFact.path else none

def isImportedCandidate (importedPaths : List (List Nat)) (candidate : CandidateFact) : Bool :=
  candidate.isTopLevelNonExtensionFunction &&
    importedPaths.any fun path => path == candidate.fqName

def isSamePackageCandidate (packagePath : List Nat) (candidate : CandidateFact) : Bool :=
  candidate.isTopLevelNonExtensionFunction && candidate.fqName.dropLast == packagePath

def importedCandidateEntries (facts : Facts) (importedPaths : List (List Nat)) :
    List (CandidateFact × Nat) :=
  facts.candidates.zipIdx.filter fun entry => isImportedCandidate importedPaths entry.1

def samePackageCandidateEntries (facts : Facts) :
    List (CandidateFact × Nat) :=
  facts.candidates.zipIdx.filter fun entry => isSamePackageCandidate facts.packagePath entry.1

def candidateInPriorityPartition (facts : Facts) (importedPaths : List (List Nat))
    (candidate : CandidateFact) : Bool :=
  isImportedCandidate importedPaths candidate || isSamePackageCandidate facts.packagePath candidate

/-- The explicit tier exists only when the overload set is exactly the explicit
import tier plus the same-package tier. Any additional member, local, nested,
extension, or otherwise unclassified candidate makes the ordinary overload set
win and disables the priority rewrite. -/
def structuralCandidates (facts : Facts) : Option (List (CandidateFact × Nat)) :=
  if facts.hasApplicableImplicitMembers then
    none
  else do
    let calleeName ← facts.calleeName
    let importedPaths := explicitImportPaths facts.imports calleeName
    if importedPaths.isEmpty then
      none
    else
      let imported := importedCandidateEntries facts importedPaths
      let samePackage := samePackageCandidateEntries facts
      if imported.isEmpty || samePackage.isEmpty ||
          !(facts.candidates.all fun candidate =>
            candidateInPriorityPartition facts importedPaths candidate) then
        none
      else
        some imported

/-- Functional-literal fit is a fact produced by Swift's type-directed parameter
mapping probe. Lean performs only the tier filtering decision: without a
functional literal every imported candidate remains eligible; with one, only
candidates whose function-typed parameters accept that literal shape remain. -/
def applicabilityCandidates (facts : Facts) : Option (List (CandidateFact × Nat)) := do
  let imported ← structuralCandidates facts
  let eligible :=
    if facts.hasFunctionalLiteralArgs then
      imported.filter fun entry => entry.1.functionalLiteralFit
    else
      imported
  if eligible.isEmpty then none else some eligible

/-- Swift's overload probe remains authoritative for type checking. Its result
is folded back as per-candidate viability facts; the explicit tier is selected
only when at least one candidate that survived the functional-literal filter is
viable. The returned tier deliberately contains all those candidates, not just
the viable subset, preserving the original overload resolution behavior. -/
def finalCandidates (facts : Facts) : Option (List (CandidateFact × Nat)) := do
  let eligible ← applicabilityCandidates facts
  if eligible.any fun entry => entry.1.probeViable then
    some eligible
  else
    none

def candidatesForPhase (facts : Facts) : SelectionPhase → Option (List (CandidateFact × Nat))
  | .structural => structuralCandidates facts
  | .applicability => applicabilityCandidates facts
  | .final => finalCandidates facts

theorem wildcard_import_never_contributes (path : List Nat) (aliasName : Option Nat) (calleeName : Nat) :
    contributesPath ⟨path, aliasName, true⟩ calleeName = false := by
  simp [contributesPath]

theorem aliased_explicit_import_matches_alias (path : List Nat) (name calleeName : Nat) :
    contributesPath ⟨path, some name, false⟩ calleeName = (name == calleeName) := rfl

theorem unaliased_explicit_import_matches_last_component (path : List Nat) (calleeName : Nat) :
    contributesPath ⟨path, none, false⟩ calleeName =
      (match path.getLast? with
      | some lastName => lastName == calleeName
      | none => false) := rfl

theorem mem_explicitImportPaths {imports : List ImportFact} {calleeName : Nat} {path : List Nat} :
    path ∈ explicitImportPaths imports calleeName ↔
      ∃ importFact, importFact ∈ imports ∧ importFact.path = path ∧
        contributesPath importFact calleeName = true := by
  simp [explicitImportPaths, List.mem_filterMap]
  constructor
  · rintro ⟨importFact, inImports, contributes, pathEq⟩
    exact ⟨importFact, inImports, pathEq, contributes⟩
  · rintro ⟨importFact, inImports, pathEq, contributes⟩
    exact ⟨importFact, inImports, contributes, pathEq⟩

theorem imported_entries_are_input_entries (facts : Facts) (importedPaths : List (List Nat))
    (entry : CandidateFact × Nat)
    (membership : entry ∈ importedCandidateEntries facts importedPaths) :
    entry ∈ facts.candidates.zipIdx := by
  exact (List.mem_filter.mp membership).1

theorem same_package_entries_are_input_entries (facts : Facts) (entry : CandidateFact × Nat)
    (membership : entry ∈ samePackageCandidateEntries facts) :
    entry ∈ facts.candidates.zipIdx := by
  exact (List.mem_filter.mp membership).1

theorem implicit_member_priority_disables_explicit_tier (facts : Facts) :
    structuralCandidates { facts with hasApplicableImplicitMembers := true } = none := by
  simp [structuralCandidates]

theorem missing_callee_disables_explicit_tier (facts : Facts) :
    structuralCandidates { facts with calleeName := none } = none := by
  simp [structuralCandidates]

theorem final_selection_requires_probe_viability
    (facts : Facts) (eligible : List (CandidateFact × Nat))
    (hApp : applicabilityCandidates facts = some eligible)
    (hNoneViable : ∀ entry ∈ eligible, entry.1.probeViable = false) :
    finalCandidates facts = none := by
  have hAny : eligible.any (fun entry => entry.1.probeViable) = false := by
    cases h : eligible.any (fun entry => entry.1.probeViable) with
    | false => rfl
    | true =>
      rcases List.any_eq_true.mp h with ⟨entry, hMem, hViable⟩
      rw [hNoneViable entry hMem] at hViable
      contradiction
  simp [finalCandidates, hApp, hAny]

theorem explicit_import_wins_over_same_package
    (facts : Facts) (calleeName : Nat) (importedPaths : List (List Nat))
    (imported samePackage : List (CandidateFact × Nat))
    (hNoImplicit : facts.hasApplicableImplicitMembers = false)
    (hCallee : facts.calleeName = some calleeName)
    (hPaths : explicitImportPaths facts.imports calleeName = importedPaths)
    (hPathsNonEmpty : importedPaths ≠ [])
    (hImp : importedCandidateEntries facts importedPaths = imported)
    (hImpNonEmpty : imported ≠ [])
    (hSame : samePackageCandidateEntries facts = samePackage)
    (hSameNonEmpty : samePackage ≠ [])
    (hPartition : ∀ c ∈ facts.candidates, candidateInPriorityPartition facts importedPaths c = true) :
    structuralCandidates facts = some imported := by
  have hSNotEmpty : samePackage.isEmpty = false := by
    cases samePackage with
    | nil => exact absurd rfl hSameNonEmpty
    | cons _ _ => rfl
  simp [structuralCandidates, Bind.bind, Option.bind, hNoImplicit, hCallee, hPaths,
    hImp, hSame, hSNotEmpty]
  exact ⟨hPathsNonEmpty, hImpNonEmpty, hPartition⟩

theorem mixed_candidate_disables_explicit_tier
    (facts : Facts) (calleeName : Nat) (cand : CandidateFact)
    (hCallee : facts.calleeName = some calleeName)
    (hMem : cand ∈ facts.candidates)
    (hOutside : candidateInPriorityPartition facts (explicitImportPaths facts.imports calleeName) cand = false) :
    structuralCandidates facts = none := by
  simp [structuralCandidates, Bind.bind, Option.bind, hCallee]
  intro _ _ _ _
  exact ⟨cand, hMem, hOutside⟩

theorem imported_entries_preserve_input_order
    (facts : Facts) (importedPaths : List (List Nat)) :
    ((importedCandidateEntries facts importedPaths).map Prod.snd).Pairwise (· < ·) := by
  unfold importedCandidateEntries
  have hSub :
      ((facts.candidates.zipIdx.filter fun entry => isImportedCandidate importedPaths entry.1).map Prod.snd).Sublist
        (facts.candidates.zipIdx.map Prod.snd) :=
    List.Sublist.map Prod.snd List.filter_sublist
  have hRange : facts.candidates.zipIdx.map Prod.snd = List.range' 0 facts.candidates.length := by
    simp
  rw [hRange] at hSub
  exact List.Pairwise.sublist hSub List.pairwise_lt_range'

theorem functional_literal_filter_selects_only_fit_candidates
    (facts : Facts) (imported eligible : List (CandidateFact × Nat)) (entry : CandidateFact × Nat)
    (hStruct : structuralCandidates facts = some imported)
    (hFuncLit : facts.hasFunctionalLiteralArgs = true)
    (hApp : applicabilityCandidates facts = some eligible)
    (hMem : entry ∈ eligible) :
    entry.1.functionalLiteralFit = true := by
  simp [applicabilityCandidates, hStruct, hFuncLit] at hApp
  rw [← hApp.2] at hMem
  exact (List.mem_filter.mp hMem).2

theorem functional_literal_without_fit_disables_tier
    (facts : Facts) (imported : List (CandidateFact × Nat))
    (hStruct : structuralCandidates facts = some imported)
    (hFuncLit : facts.hasFunctionalLiteralArgs = true)
    (hNoFit : ∀ entry ∈ imported, entry.1.functionalLiteralFit = false) :
    applicabilityCandidates facts = none := by
  have hEmpty : (imported.filter fun entry => entry.1.functionalLiteralFit) = [] := by
    rw [List.filter_eq_nil_iff]
    intro entry hMem
    simp [hNoFit entry hMem]
  simp [applicabilityCandidates, hStruct, hFuncLit, hEmpty]

end ParserProofs.ExplicitImportTier

namespace ParserProofs.ImportedMethodResolution

structure Shape where
  arity : UInt64
  isSuspend : Bool
  deriving BEq

structure Candidate where
  index : Nat
  symbolID : UInt64
  isIndexed : Bool
  compactShape : Option Shape
  shellShape : Option Shape

structure Signatures (m : Type → Type) where
  requested : m ByteArray
  indexed : Nat → m ByteArray
  loadShape : Nat → m (Option Shape)
  mangled : Nat → m ByteArray

private def bySymbolID (candidates : List Candidate) : List Candidate :=
  candidates.mergeSort (fun a b => a.symbolID ≤ b.symbolID)

private def firstMatch [Monad m] (candidates : List Candidate)
    (isMatch : Nat → m Bool) : m (Option Nat) := do
  for candidate in candidates do
    if ← isMatch candidate.index then
      return some candidate.index
  return none

def resolve [Monad m] (shape : Shape) (candidates : List Candidate)
    (signatures : Signatures m) : m (Option Nat) := do
  let indexed := bySymbolID (candidates.filter (fun c => c.compactShape == some shape))
  let indexedFallback := indexed.head?.map (·.index)
  let allIndexed := candidates.all (·.isIndexed)
  if allIndexed && indexed.length ≤ 1 then
    return indexedFallback

  let requested ← signatures.requested
  if allIndexed then
    if requested.isEmpty then
      return indexedFallback
    if let some exact ← firstMatch indexed (fun i => return (← signatures.indexed i).data == requested.data) then
      return some exact

  let mut loadedInInputOrder := []
  for candidate in candidates do
    if candidate.shellShape.all (· == shape) then
      if (← signatures.loadShape candidate.index) == some shape then
        loadedInInputOrder := candidate :: loadedInInputOrder
  let loaded := bySymbolID loadedInInputOrder.reverse
  if !requested.isEmpty then
    if let some exact ← firstMatch loaded (fun i => return (← signatures.mangled i).data == requested.data) then
      return some exact
    let canonical := MangledTypeParameterIDs.canonicalizeBytes requested.toList
    if let some matching ← firstMatch loaded (fun i => do
        let mangled ← signatures.mangled i
        return MangledTypeParameterIDs.canonicalizeBytes mangled.toList == canonical) then
      return some matching
    if !allIndexed then
      if let some exact ← firstMatch indexed (fun i => return (← signatures.indexed i).data == requested.data) then
        return some exact

  return (loaded.head?.map (·.index)).or indexedFallback

theorem compactSingle (shape : Shape) (candidate : Candidate)
    (signatures : Signatures Id) (indexed : candidate.isIndexed = true)
    (isMatch : (candidate.compactShape == some shape) = true) :
    resolve shape [candidate] signatures = some candidate.index := by
  simp [resolve, bySymbolID, indexed, isMatch, pure]

end ParserProofs.ImportedMethodResolution

namespace ParserProofs.ImportedNominalLayoutValidation

open ParserProofs.JSONRPCFrame (ByteInput byteSeq3)
open ParserProofs.LayoutKeySlots (atSign parseSlotInteger)

def validIndex (bytes : ByteInput) (start finish maximum : Nat) : Bool :=
  match parseSlotInteger bytes start finish with
  | .failure => false
  | .value index => index >= 0 && index.natAbs <= maximum

def validEntry (bytes : ByteInput) (finish count maximum : Nat)
    (lastAt : Option Nat) : Bool :=
  count < maximum && (lastAt.all fun atIndex => validIndex bytes (atIndex + 1) finish maximum)

def scanSlots (bytes : ByteInput) (separator : UInt8) (maximum : Nat)
    (index entryStart count : Nat) (lastAt : Option Nat) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    if index >= bytes.size then
      index == entryStart || validEntry bytes index count maximum lastAt
    else
      let byte := bytes.read index
      if byte == separator then
        if index == entryStart then
          scanSlots bytes separator maximum (index + 1) (index + 1) count none fuel
        else if validEntry bytes index count maximum lastAt then
          scanSlots bytes separator maximum (index + 1) (index + 1) (count + 1) none fuel
        else
          false
      else
        let lastAt := if byte == atSign then some index else lastAt
        scanSlots bytes separator maximum (index + 1) entryStart count lastAt fuel

def validateSlots (bytes : ByteInput) (allowsV2 : Bool) (maximum : Nat) : Bool :=
  let v2 := allowsV2 && byteSeq3 bytes 0 0x76 0x32 0x3A
  let start := if v2 then 3 else 0
  let separator : UInt8 := if v2 then 0x7C else 0x2C
  scanSlots bytes separator maximum start start 0 none (bytes.size - start + 1)

end ParserProofs.ImportedNominalLayoutValidation

namespace ParserProofs.ImportedObjectDispatchReceivers

abbrev Atom := UInt64

structure Import where
  index : Nat
  wildcard : Bool
  lastName : Option Atom
  alias : Option Atom

def Import.isVisibleAs (decl : Import) (name : Atom) : Bool :=
  decl.wildcard || (decl.alias.or decl.lastName == some name)

def Import.matchesMember (decl : Import) (member : Atom) : Bool :=
  decl.wildcard || decl.lastName == some member

structure Lookup (m : Type → Type) where
  functionName : Atom → m (Option Atom)
  accessorProperty : Atom → m (Option Atom)
  parent : Atom → m (Option Atom)
  isProperty : Atom → m Bool
  symbolName : Atom → m (Option Atom)
  extensionOwner : Atom → m (Option Atom)
  isDispatchOwner : Atom → m Bool
  lookupImport : Import → m Nat
  isJavaMethod : Atom → m Bool
  companion : Nat → m (Option Atom)
  derivedObject : Nat → Atom → m (Option Atom)

private def resolveImport [Monad m] (lookup : Lookup m) (candidate owner : Atom)
    (decl : Import) : m (Option Atom) := do
  let count ← lookup.lookupImport decl
  if ← lookup.isJavaMethod candidate then
    for i in [:count] do
      if (← lookup.companion i) == some owner then
        return some owner
  for i in [:count] do
    if let some object ← lookup.derivedObject i owner then
      return some object
  return none

def resolveCandidate [Monad m] (lookup : Lookup m) (imports : Array Import)
    (candidate : Atom) : m (Option Atom) := do
  let some functionName ← lookup.functionName candidate | return none
  let mut property ← lookup.accessorProperty candidate
  if property.isNone then
    if let some parent ← lookup.parent candidate then
      if ← lookup.isProperty parent then
        property := some parent
  let member ← match property with
    | some accessor => (·.getD functionName) <$> lookup.symbolName accessor
    | none => pure functionName
  let mut owner ← lookup.extensionOwner candidate
  if owner.isNone then
    if let some accessor := property then
      owner ← lookup.parent accessor
  if owner.isNone then
    owner ← lookup.parent candidate
  let some dispatchOwner := owner | return none
  if !(← lookup.isDispatchOwner dispatchOwner) then
    return none
  for decl in imports do
    if decl.matchesMember member then
      if let some receiver ← resolveImport lookup candidate dispatchOwner decl then
        return some receiver
  return none

theorem aliasExposesOriginalMember (index : Nat) (original alias : Atom) :
    (Import.mk index false (some original) (some alias)).isVisibleAs alias = true ∧
    (Import.mk index false (some original) (some alias)).matchesMember original = true := by
  simp [Import.isVisibleAs, Import.matchesMember, Option.or]

theorem wildcardExposesAnyMember (index : Nat) (lastName alias : Option Atom) (name member : Atom) :
    (Import.mk index true lastName alias).isVisibleAs name = true ∧
    (Import.mk index true lastName alias).matchesMember member = true := by
  simp [Import.isVisibleAs, Import.matchesMember]

end ParserProofs.ImportedObjectDispatchReceivers

set_option warningAsError true

namespace SymbolRecognition

structure Candidate where
  symbolCode : Nat
  spelling : List UInt8
  deriving DecidableEq, Repr

structure Recognition where
  symbolCode : Nat
  consumed : Nat
  deriving DecidableEq, Repr

def candidate (symbolCode : Nat) (spelling : List UInt8) : Candidate :=
  ⟨symbolCode, spelling⟩

def genericCandidates : List Candidate := [
  candidate 13 [0x3D, 0x3D, 0x3D],
  candidate 14 [0x21, 0x3D, 0x3D],
  candidate 26 [0x2E, 0x2E, 0x3C],
  candidate 5 [0x2B, 0x2B],
  candidate 6 [0x2D, 0x2D],
  candidate 8 [0x26, 0x26],
  candidate 9 [0x7C, 0x7C],
  candidate 11 [0x3D, 0x3D],
  candidate 12 [0x21, 0x3D],
  candidate 16 [0x3C, 0x3D],
  candidate 18 [0x3E, 0x3D],
  candidate 20 [0x2B, 0x3D],
  candidate 21 [0x2D, 0x3D],
  candidate 22 [0x2A, 0x3D],
  candidate 23 [0x2F, 0x3D],
  candidate 24 [0x25, 0x3D],
  candidate 25 [0x2E, 0x2E],
  candidate 27 [0x3F, 0x3F],
  candidate 29 [0x3F, 0x2E],
  candidate 30 [0x3F, 0x3A],
  candidate 31 [0x21, 0x21],
  candidate 32 [0x3A, 0x3A],
  candidate 37 [0x2D, 0x3E],
  candidate 38 [0x3D, 0x3E],
  candidate 0 [0x2B],
  candidate 1 [0x2D],
  candidate 2 [0x2A],
  candidate 3 [0x2F],
  candidate 4 [0x25],
  candidate 7 [0x26],
  candidate 10 [0x21],
  candidate 15 [0x3C],
  candidate 17 [0x3E],
  candidate 19 [0x3D],
  candidate 28 [0x3F],
  candidate 33 [0x2C],
  candidate 34 [0x2E],
  candidate 35 [0x3B],
  candidate 36 [0x3A],
  candidate 39 [0x28],
  candidate 40 [0x29],
  candidate 41 [0x5B],
  candidate 42 [0x5D],
  candidate 43 [0x7B],
  candidate 44 [0x7D],
  candidate 45 [0x40],
  candidate 46 [0x23]
]

def Candidate.matches (candidate : Candidate) (input : List UInt8) : Bool :=
  candidate.spelling.isPrefixOf input

def firstMatch (input : List UInt8) : List Candidate → Option Candidate
  | [] => none
  | head :: tail => if head.matches input then some head else firstMatch input tail

def Ordered : List Candidate → Prop
  | [] => True
  | head :: tail =>
      tail.all (fun candidate => decide (candidate.spelling.length ≤ head.spelling.length)) = true ∧
        Ordered tail

theorem genericCandidatesOrdered : Ordered genericCandidates := by
  simp [Ordered, genericCandidates, candidate]

theorem orderedBoundsTail {head : Candidate} {tail : List Candidate}
    (ordered : Ordered (head :: tail)) (candidate : Candidate) (member : candidate ∈ tail) :
    candidate.spelling.length ≤ head.spelling.length := by
  have bound := (List.all_eq_true.mp ordered.1) candidate member
  exact of_decide_eq_true bound

theorem firstMatchIsLongest (input : List UInt8) :
    ∀ (candidates : List Candidate) (chosen : Candidate),
      Ordered candidates →
      firstMatch input candidates = some chosen →
      ∀ candidate, candidate ∈ candidates →
        Candidate.matches candidate input = true →
          candidate.spelling.length ≤ chosen.spelling.length := by
  intro candidates
  induction candidates with
  | nil =>
    intro chosen _ matched candidate member _
    simp [firstMatch] at matched
  | cons head tail ih =>
    intro chosen ordered matched candidate member candidateMatches
    cases headMatches : Candidate.matches head input with
    | false =>
      have tailMatched : firstMatch input tail = some chosen := by
        simpa [firstMatch, headMatches] using matched
      simp only [List.mem_cons] at member
      rcases member with same | member
      · subst candidate
        simp [headMatches] at candidateMatches
      · exact ih chosen ordered.2 tailMatched candidate member candidateMatches
    | true =>
      have chosenIsHead : chosen = head := by
        simpa [firstMatch, headMatches] using matched.symm
      subst chosen
      simp only [List.mem_cons] at member
      rcases member with same | member
      · subst candidate
        exact Nat.le_refl _
      · exact orderedBoundsTail ordered candidate member

def recognizeGeneric (input : List UInt8) : Option Recognition :=
  (firstMatch input genericCandidates).map fun matched =>
    ⟨matched.symbolCode, matched.spelling.length⟩

theorem genericRecognitionIsLongest (input : List UInt8) (chosen : Recognition)
    (recognized : recognizeGeneric input = some chosen) :
    ∀ candidate, candidate ∈ genericCandidates →
      Candidate.matches candidate input = true →
        candidate.spelling.length ≤ chosen.consumed := by
  unfold recognizeGeneric at recognized
  cases matched : firstMatch input genericCandidates with
  | none =>
    simp [matched] at recognized
  | some selected =>
    simp [matched] at recognized
    have chosenIsSelected : chosen = ⟨selected.symbolCode, selected.spelling.length⟩ := by
      exact recognized.symm
    subst chosen
    exact firstMatchIsLongest input genericCandidates selected genericCandidatesOrdered
      matched

def isIdentifierContinue (byte : UInt8) : Bool :=
  let value := byte.toNat
  value == 0x5F ||
    decide (0x41 ≤ value ∧ value ≤ 0x5A) ||
    decide (0x61 ≤ value ∧ value ≤ 0x7A) ||
    decide (0x30 ≤ value ∧ value ≤ 0x39) ||
    decide (0x80 ≤ value)

def identifierBoundary : List UInt8 → Bool
  | [] => true
  | next :: _ => !isIdentifierContinue next

def specialBangBang (input : List UInt8) : Bool :=
  match input with
  | first :: second :: third :: fourth :: rest =>
      first == 0x21 && second == 0x21 && third == 0x69 &&
        (fourth == 0x73 || fourth == 0x6E) && identifierBoundary rest
  | _ => false

def specialQuestionDoubleColon (input : List UInt8) : Bool :=
  match input with
  | first :: second :: third :: _ =>
      first == 0x3F && second == 0x3A && third == 0x3A
  | _ => false

def recognize (input : List UInt8) : Option Recognition :=
  if specialBangBang input then some ⟨10, 1⟩
  else if specialQuestionDoubleColon input then some ⟨28, 1⟩
  else recognizeGeneric input

def recognitionWidth : Option Recognition → Nat
  | none => 0
  | some result => result.consumed

theorem doubleBangIsPriorityForIs (suffix : List UInt8)
    (boundary : identifierBoundary suffix = true) :
    recognize ([0x21, 0x21, 0x69, 0x73] ++ suffix) = some ⟨10, 1⟩ := by
  simp [recognize, specialBangBang, boundary]

theorem doubleBangIsPriorityForIn (suffix : List UInt8)
    (boundary : identifierBoundary suffix = true) :
    recognize ([0x21, 0x21, 0x69, 0x6E] ++ suffix) = some ⟨10, 1⟩ := by
  simp [recognize, specialBangBang, boundary]

theorem questionDoubleColonIsPriority (suffix : List UInt8) :
    recognize ([0x3F, 0x3A, 0x3A] ++ suffix) = some ⟨28, 1⟩ := by
  cases suffix <;> simp [recognize, specialBangBang, specialQuestionDoubleColon]

theorem firstMatchNoneOfNoMatch (input : List UInt8) :
    ∀ candidates : List Candidate,
      (∀ candidate, candidate ∈ candidates → Candidate.matches candidate input = false) →
        firstMatch input candidates = none := by
  intro candidates
  induction candidates with
  | nil =>
    intro _
    rfl
  | cons head tail ih =>
    intro noMatches
    have headMisses : Candidate.matches head input = false := noMatches head (by simp)
    have tailMisses : ∀ candidate, candidate ∈ tail → Candidate.matches candidate input = false := by
      intro candidate member
      exact noMatches candidate (by simp [member])
    simp [firstMatch, headMisses, ih tailMisses]

theorem genericMismatchConsumesNothing (input : List UInt8)
    (noMatches : ∀ candidate, candidate ∈ genericCandidates →
      Candidate.matches candidate input = false) :
    recognitionWidth (recognizeGeneric input) = 0 := by
  have noRecognition : recognizeGeneric input = none := by
    unfold recognizeGeneric
    simp [firstMatchNoneOfNoMatch input genericCandidates noMatches]
  simp [noRecognition, recognitionWidth]

theorem mismatchConsumesNothing (input : List UInt8)
    (noBangBang : specialBangBang input = false)
    (noQuestionDoubleColon : specialQuestionDoubleColon input = false)
    (noMatches : ∀ candidate, candidate ∈ genericCandidates →
      Candidate.matches candidate input = false) :
    recognitionWidth (recognize input) = 0 := by
  simp only [recognize, noBangBang, noQuestionDoubleColon]
  exact genericMismatchConsumesNothing input noMatches

end SymbolRecognition
