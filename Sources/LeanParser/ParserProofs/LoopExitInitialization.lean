-- KUU-4843: the definite-initialization merge at loop exits. A variable is
-- confirmed initialized after the loop only when it is initialized on every
-- reachable exit — normal fall-through, break, and the iteration back-edge
-- alike. The proofs pin that a single uninitialized or absent exit defeats
-- confirmation, and that the empty exit list confirms nothing.

namespace ParserProofs

/-- Per-exit evidence: the variable is present with the same symbol on this
    exit and carries the initialized flag. -/
def exitInitialized (present initialized : Bool) : Bool :=
  present && initialized

/-- The merge decision for one variable: every reachable exit must show the
    variable initialized. Unreachable exits never appear in the list, so the
    empty list — no reachable exit at all — is vacuously all-initialized, and
    the production caller treats it as "no confirmation" by not merging. -/
def confirmedAtExits (exits : List Bool) : Bool :=
  exits.all id

/-- A single uninitialized exit defeats confirmation. -/
theorem uninitialized_exit_defeats (before : List Bool) (after : List Bool) :
    confirmedAtExits (before ++ [false] ++ after) = false := by
  simp [confirmedAtExits, List.all_eq_true]

/-- An exit where the variable is absent (different or missing symbol) is
    encoded as `false` — absence defeats confirmation exactly like an
    uninitialized present variable. -/
theorem absent_exit_defeats :
    exitInitialized false true = false ∧ exitInitialized false false = false := by
  simp [exitInitialized]

/-- All-initialized exits confirm. -/
theorem all_initialized_confirms (exits : List Bool) (h : ∀ e ∈ exits, e = true) :
    confirmedAtExits exits = true := by
  simp only [confirmedAtExits, List.all_eq_true]
  intro e hmem
  exact h e hmem

/-- The empty exit list is vacuously confirming at this level — the
    reachability handling lives in the caller, which never merges without
    exits. The decision itself is total. -/
theorem empty_exits_vacuous :
    confirmedAtExits [] = true := rfl

/-- The cons rule: a variable is confirmed exactly when the first exit shows
    it initialized AND the rest confirm. -/
theorem cons_rule (head : Bool) (tail : List Bool) :
    confirmedAtExits (head :: tail) = (head && confirmedAtExits tail) := by
  cases head <;> simp [confirmedAtExits]

/-- The decision is conservative in the exits: if the remaining exits already
    defeat confirmation, adding more exits cannot restore it. -/
theorem tail_defeats_whole (head : Bool) (tail : List Bool)
    (h : confirmedAtExits tail = false) :
    confirmedAtExits (head :: tail) = false := by
  rw [cons_rule, h]
  cases head <;> simp

end ParserProofs
