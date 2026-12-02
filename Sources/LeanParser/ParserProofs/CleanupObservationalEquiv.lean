-- KUU-4889: observational equivalence for cleanup transformations. Execution
-- is modeled as a sequence of observable side effects terminated by a
-- control outcome — normal return, throw, or non-local return to a target.
-- Two runs are observationaly equivalent when their effect sequences and
-- outcomes coincide; a transformation that reorders, drops, duplicates, or
-- re-runs effects or changes the outcome is detectable. The proof examples
-- cover competing throw/return cleanups, multiple effects, and protected
-- regions.

namespace ParserProofs

/-- Control outcomes of a run. -/
inductive ControlOutcome where
  | normalReturn
  | throwIt
  | nonLocalReturn (target : Nat)
  deriving DecidableEq, Repr

/-- A run: observable effects in order, then the control outcome. -/
structure Run where
  effects : List Nat
  outcome : ControlOutcome
  deriving DecidableEq, Repr

/-- Observational equivalence is equality of the observable trace. -/
def obsEquiv (a b : Run) : Prop := a = b

/-- A cleanup appends its own effects and possibly replaces the outcome. -/
structure Cleanup where
  effects : List Nat
  /-- `some r` overrides the outcome (e.g. a non-local return); `none`
      propagates the incoming outcome. -/
  override : Option ControlOutcome

/-- Run a protected body then its cleanup: effects concatenate in order and
    the cleanup's override wins when present. -/
def runWithCleanup (body : Run) (cleanup : Cleanup) : Run :=
  { effects := body.effects ++ cleanup.effects
    outcome := cleanup.override.getD body.outcome }

-- ---------------------------------------------------------------------------
-- Proof example 1: throw and return competing in cleanup. A cleanup that
-- overrides a throw with a non-local return produces a different observable
-- outcome than one that propagates the throw — the two transformations are
-- distinguishable.
-- ---------------------------------------------------------------------------

theorem throw_override_distinguishable :
    let body : Run := ⟨[1], .throwIt⟩
    let swallowing : Cleanup := ⟨[2], some (.nonLocalReturn 0)⟩
    let propagating : Cleanup := ⟨[2], none⟩
    runWithCleanup body swallowing ≠ runWithCleanup body propagating := by
  simp [runWithCleanup]

/-- Both transformations preserve effect ORDER even when the outcome
    differs: the body's effects precede the cleanup's. -/
theorem cleanup_effect_order (body : Run) (cleanup : Cleanup) :
    (runWithCleanup body cleanup).effects = body.effects ++ cleanup.effects := rfl

-- ---------------------------------------------------------------------------
-- Proof example 2: multiple effects. Duplicating a cleanup effect is
-- observable — execution counts cannot change unnoticed.
-- ---------------------------------------------------------------------------

theorem duplicated_effect_detectable :
    let body : Run := ⟨[1, 2], .normalReturn⟩
    let once : Cleanup := ⟨[3], none⟩
    let twice : Cleanup := ⟨[3, 3], none⟩
    runWithCleanup body once ≠ runWithCleanup body twice := by
  simp [runWithCleanup]

/-- Reordering two distinct effects is observable. -/
theorem reordered_effects_detectable :
    let forward : Run := ⟨[1, 2], .normalReturn⟩
    let backward : Run := ⟨[2, 1], .normalReturn⟩
    ¬obsEquiv forward backward := by
  simp [obsEquiv]

-- ---------------------------------------------------------------------------
-- Proof example 3: protected regions. A throw inside the protected region
-- still runs the cleanup exactly once — the cleanup effects are observed
-- after the body's, and the throw propagates when not overridden.
-- ---------------------------------------------------------------------------

theorem protected_throw_runs_cleanup_once :
    runWithCleanup ⟨[10], .throwIt⟩ ⟨[20], none⟩ = ⟨[10, 20], .throwIt⟩ := rfl

/-- A normal return through the same shape observes the same single cleanup
    execution. -/
theorem protected_return_runs_cleanup_once :
    runWithCleanup ⟨[10], .normalReturn⟩ ⟨[20], none⟩ = ⟨[10, 20], .normalReturn⟩ := rfl

/-- A non-local return out of the protected region is not re-targeted by a
    propagating cleanup. -/
theorem nonlocal_return_target_preserved (target : Nat) :
    runWithCleanup ⟨[], .nonLocalReturn target⟩ ⟨[5], none⟩
      = ⟨[5], .nonLocalReturn target⟩ := rfl

-- ---------------------------------------------------------------------------
-- Observational equivalence is an equivalence relation.
-- ---------------------------------------------------------------------------

theorem obsEquiv_refl (a : Run) : obsEquiv a a := rfl

theorem obsEquiv_symm {a b : Run} : obsEquiv a b → obsEquiv b a := Eq.symm

theorem obsEquiv_trans {a b c : Run} : obsEquiv a b → obsEquiv b c → obsEquiv a c := Eq.trans

end ParserProofs
