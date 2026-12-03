-- KUU-4894: an abstract model of the coroutine state machine that
-- `CoroutineLoweringPass+StateMachine.swift` emits. The machine is a list of
-- states; each state emits its observable side effects exactly once when
-- entered and then either falls through, completes, throws, or suspends.
-- A resume re-enters execution AFTER the suspension state, so the effects of
-- every state before the suspension point are observed exactly once — the
-- proof examples pin this down for symbolic effect counts.

namespace ParserProofs

/-- What a state does when control leaves it. -/
inductive SMStep where
  /-- Fall through to the next state. -/
  | advance
  /-- Suspend until a resume delivers a value. -/
  | suspendValue
  /-- Suspend until a resume delivers a value or rethrows an exception. -/
  | suspendOrThrow
  /-- Return normally. -/
  | complete
  /-- Throw, aborting the machine. -/
  | throwError

/-- One machine state: effects emitted on entry and its step. -/
structure SMState where
  effectsOnEntry : Nat
  step : SMStep

/-- The outcome of running the machine. -/
inductive SMOutcome where
  /-- Completed normally with the total observed effects. -/
  | completed (effects : Nat)
  /-- Aborted by an exception with the effects observed before the abort. -/
  | thrown (effects : Nat)
  /-- Suspended; the remaining states start at the suspension state itself,
      and `effects` have been observed so far. -/
  | suspended (remaining : List SMState) (effects : Nat)

/-- Run synchronously until completion, a throw, or the first suspension.
    Each state is entered at most once because the recursion consumes the
    state list. -/
def runSync : List SMState → Nat → SMOutcome
  | [], acc => .completed acc
  | s :: rest, acc =>
      let acc' := acc + s.effectsOnEntry
      match s.step with
      | .advance => runSync rest acc'
      | .suspendValue => .suspended (s :: rest) acc'
      | .suspendOrThrow => .suspended (s :: rest) acc'
      | .complete => .completed acc'
      | .throwError => .thrown acc'

/-- A resume event delivered to a suspended machine. -/
inductive Resume where
  | value
  | exception

/-- Resume a suspended machine. A value continues at the state AFTER the
    suspension point — the suspended state's own effects are not replayed.
    An exception delivered to a `suspendOrThrow` state rethrows immediately;
    delivered to a `suspendValue` state it also aborts (there is no value to
    continue with). -/
def resume (event : Resume) : List SMState → Nat → SMOutcome
  | s :: rest, acc =>
      match event, s.step with
      | .value, _ => runSync rest acc
      | .exception, _ => .thrown acc
  | [], acc => .thrown acc

-- ---------------------------------------------------------------------------
-- Proof example 1: synchronous completion. A machine that never suspends
-- completes with exactly the sum of its states' effects, each counted once.
-- ---------------------------------------------------------------------------

theorem sync_completion (a b : Nat) :
    runSync [⟨a, .advance⟩, ⟨b, .complete⟩] 0 = .completed (a + b) := by
  simp [runSync, Nat.add_comm]

-- ---------------------------------------------------------------------------
-- Proof example 2: two-stage suspend. With symbolic effect counts a b c,
-- the machine suspends twice and completes with a + b + c — every state's
-- effects observed exactly once across both resumes.
-- ---------------------------------------------------------------------------

theorem two_stage_suspend_first (a b c : Nat) :
    runSync [⟨a, .suspendValue⟩, ⟨b, .suspendOrThrow⟩, ⟨c, .complete⟩] 0
      = .suspended [⟨a, .suspendValue⟩, ⟨b, .suspendOrThrow⟩, ⟨c, .complete⟩] a := by
  simp [runSync]

theorem two_stage_suspend_second (a b c : Nat) :
    resume .value [⟨a, .suspendValue⟩, ⟨b, .suspendOrThrow⟩, ⟨c, .complete⟩] a
      = .suspended [⟨b, .suspendOrThrow⟩, ⟨c, .complete⟩] (a + b) := by
  simp [resume, runSync]

/-- The key no-replay property: after both resumes the total is a + b + c.
    Since a, b, c are arbitrary, each state's effects contribute exactly once;
    in particular the pre-suspension effects a (and b) are never re-observed. -/
theorem two_stage_suspend_completion (a b c : Nat) :
    resume .value [⟨b, .suspendOrThrow⟩, ⟨c, .complete⟩] (a + b)
      = .completed (a + b + c) := by
  simp [resume, runSync, Nat.add_assoc]

-- ---------------------------------------------------------------------------
-- Proof example 3: resume exception. An exception delivered to a suspended
-- machine aborts it with exactly the effects observed before the suspension
-- point — nothing is replayed and nothing after the suspension is observed.
-- ---------------------------------------------------------------------------

theorem resume_exception_aborts (a b : Nat) :
    resume .exception [⟨a, .suspendOrThrow⟩, ⟨b, .complete⟩] a = .thrown a := by
  simp [resume]

/-- Composing the run: machine suspends with `a` observed, then the exception
    resume yields `thrown a` — the final observation contains only the
    pre-suspension effects, once. -/
theorem resume_exception_end_to_end (a b : Nat) :
    runSync [⟨a, .suspendOrThrow⟩, ⟨b, .complete⟩] 0
      = .suspended [⟨a, .suspendOrThrow⟩, ⟨b, .complete⟩] a
    ∧ resume .exception [⟨a, .suspendOrThrow⟩, ⟨b, .complete⟩] a = .thrown a := by
  exact ⟨by simp [runSync], by simp [resume]⟩

-- ---------------------------------------------------------------------------
-- General properties.
-- ---------------------------------------------------------------------------

/-- Effects accumulate monotonically within one synchronous pass: the
    accumulator never decreases, so no effects are ever un-observed. -/
theorem runSync_effects_monotone : ∀ (states : List SMState) (acc : Nat),
    (match runSync states acc with
     | .completed e => acc ≤ e
     | .thrown e => acc ≤ e
     | .suspended _ e => acc ≤ e) := by
  intro states
  induction states with
  | nil => intro acc; simp [runSync]
  | cons s rest ih =>
      intro acc
      simp only [runSync]
      cases s.step with
      | advance =>
          have h := ih (acc + s.effectsOnEntry)
          have le : acc ≤ acc + s.effectsOnEntry := Nat.le_add_right acc s.effectsOnEntry
          cases hr : runSync rest (acc + s.effectsOnEntry) with
          | completed e =>
              simp only [hr] at h
              exact Nat.le_trans le h
          | thrown e =>
              simp only [hr] at h
              exact Nat.le_trans le h
          | suspended rem e =>
              simp only [hr] at h
              exact Nat.le_trans le h
      | suspendValue => simp
      | suspendOrThrow => simp
      | complete => simp [Nat.le_add_right]
      | throwError => simp [Nat.le_add_right]

end ParserProofs
