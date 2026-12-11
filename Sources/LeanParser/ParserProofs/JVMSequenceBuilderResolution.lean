set_option warningAsError true

namespace ParserProofs.JVMSequenceBuilderResolution

/-- One visibility-filtered candidate as observed by Swift Sema. Only scalar
facts cross the ABI; scope construction and visibility filtering stay in Swift. -/
structure Candidate where
  hasSymbol : Bool
  isFunction : Bool
  isResidualStdlib : Bool
  isSynthetic : Bool
  name : Nat
  fqNameCount : Nat
  fqName0 : Nat
  fqName1 : Nat
  fqName2 : Nat
deriving DecidableEq, Repr

/-- JVM builder-selection inputs that are independent of the candidate list. -/
structure Environment where
  requiresResolvedLibraryCalls : Bool
  hasName : Bool
  localShadowed : Bool
  kotlin : Nat
  sequences : Nat
  sequenceName : Nat
  iteratorName : Nat
deriving DecidableEq, Repr

structure ScanState where
  selection : Option Nat
  rejected : Bool
deriving DecidableEq, Repr

def initialScanState : ScanState := ⟨none, false⟩

def matchesStdlibBuilderFQName (env : Environment) (candidate : Candidate) : Bool :=
  candidate.fqNameCount == 3
    && candidate.fqName0 == env.kotlin
    && candidate.fqName1 == env.sequences
    && (candidate.fqName2 == env.sequenceName || candidate.fqName2 == env.iteratorName)

/-- One left-to-right scan step. A user-defined non-synthetic function, or two
accepted stdlib builders with different symbols, rejects the builder interception. -/
def scanStep (env : Environment) (state : ScanState) (candidate : Candidate) : ScanState :=
  if state.rejected || !candidate.hasSymbol || !candidate.isFunction then
    state
  else if candidate.isResidualStdlib && matchesStdlibBuilderFQName env candidate then
    match state.selection with
    | none => { state with selection := some candidate.name, rejected := false }
    | some existing =>
      if existing == candidate.name then
        state
      else
        { state with rejected := true }
  else if !candidate.isResidualStdlib && !candidate.isSynthetic then
    { state with rejected := true }
  else
    state

/-- Fold candidates in source order and stop as soon as `scanStep` rejects. -/
def scanLoop (env : Environment) (state : ScanState) : List Candidate → ScanState
  | [] => state
  | candidate :: rest =>
    let next := scanStep env state candidate
    if next.rejected then
      next
    else
      scanLoop env next rest

def scan (env : Environment) (candidates : List Candidate) : ScanState :=
  scanLoop env initialScanState candidates

/-- The complete JVM sequence-builder name decision. The result is the selected
interned-name identifier; rejection and absence both mean no interception. -/
def resolve (env : Environment) (candidates : List Candidate) : Option Nat :=
  if env.requiresResolvedLibraryCalls && env.hasName && !env.localShadowed then
    let final := scan env candidates
    if final.rejected then none else final.selection
  else
    none

theorem scanLoop_stops_after_rejection (env : Environment) (state : ScanState) (candidates : List Candidate)
    (rejected : state.rejected = true) :
    scanLoop env state candidates = state := by
  cases candidates with
  | nil => rfl
  | cons candidate rest =>
    simp [scanLoop, scanStep, rejected]

theorem scanStep_ignores_missing_or_nonfunction (env : Environment) (state : ScanState) (candidate : Candidate)
    (ignored : state.rejected = true ∨ candidate.hasSymbol = false ∨ candidate.isFunction = false) :
    scanStep env state candidate = state := by
  unfold scanStep
  cases ignored with
  | inl rejected => simp [rejected]
  | inr tail =>
    cases tail with
    | inl missing => simp [missing]
    | inr nonfunction => simp [nonfunction]

theorem scanStep_user_function_rejects (env : Environment) (state : ScanState) (candidate : Candidate)
    (active : state.rejected = false) (hasSymbol : candidate.hasSymbol = true)
    (isFunction : candidate.isFunction = true) (notStdlib : candidate.isResidualStdlib = false)
    (notSynthetic : candidate.isSynthetic = false) :
    (scanStep env state candidate).rejected = true := by
  simp [scanStep, active, hasSymbol, isFunction, notStdlib, notSynthetic]

theorem resolve_requires_library_mode (env : Environment) (candidates : List Candidate)
    (disabled : env.requiresResolvedLibraryCalls = false) :
    resolve env candidates = none := by
  simp [resolve, disabled]

theorem resolve_requires_a_name (env : Environment) (candidates : List Candidate)
    (missing : env.hasName = false) :
    resolve env candidates = none := by
  simp [resolve, missing]

theorem resolve_local_shadow_disables_interception (env : Environment) (candidates : List Candidate)
    (shadowed : env.localShadowed = true) :
    resolve env candidates = none := by
  simp [resolve, shadowed]

theorem resolve_empty_candidates_selects_nothing (env : Environment) :
    resolve env [] = none := by
  by_cases gate : env.requiresResolvedLibraryCalls && env.hasName && !env.localShadowed
  · simp [resolve, gate, scan, scanLoop, initialScanState]
  · simp [resolve, gate]

private def fixtureEnv : Environment :=
  { requiresResolvedLibraryCalls := true
    hasName := true
    localShadowed := false
    kotlin := 10
    sequences := 20
    sequenceName := 30
    iteratorName := 31 }

private def stdlibCandidate (name terminal : Nat) : Candidate :=
  { hasSymbol := true
    isFunction := true
    isResidualStdlib := true
    isSynthetic := false
    name := name
    fqNameCount := 3
    fqName0 := 10
    fqName1 := 20
    fqName2 := terminal }

theorem resolve_accepts_sequence_and_iterator_factories :
    resolve fixtureEnv [stdlibCandidate 40 30] = some 40
    ∧ resolve fixtureEnv [stdlibCandidate 41 31] = some 41 := by
  native_decide

theorem resolve_rejects_conflicting_factory_names :
    resolve fixtureEnv [stdlibCandidate 40 30, stdlibCandidate 41 30] = none := by
  native_decide

theorem resolve_accepts_repeated_factory_name :
    resolve fixtureEnv [stdlibCandidate 40 30, stdlibCandidate 40 31] = some 40 := by
  native_decide

theorem resolve_rejects_non_synthetic_user_candidate_before_later_stdlib_candidate :
    resolve fixtureEnv [
      { hasSymbol := true
        isFunction := true
        isResidualStdlib := false
        isSynthetic := false
        name := 50
        fqNameCount := 3
        fqName0 := 10
        fqName1 := 20
        fqName2 := 30 },
      stdlibCandidate 40 30
    ] = none := by
  native_decide

theorem resolve_ignores_synthetic_user_and_nonfunction_candidates :
    resolve fixtureEnv [
      { hasSymbol := true
        isFunction := true
        isResidualStdlib := false
        isSynthetic := true
        name := 50
        fqNameCount := 0
        fqName0 := 0
        fqName1 := 0
        fqName2 := 0 },
      { hasSymbol := true
        isFunction := false
        isResidualStdlib := false
        isSynthetic := false
        name := 51
        fqNameCount := 0
        fqName0 := 0
        fqName1 := 0
        fqName2 := 0 },
      stdlibCandidate 40 30
    ] = some 40 := by
  native_decide

end ParserProofs.JVMSequenceBuilderResolution
