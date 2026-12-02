import Init

namespace ParserProofs.WasmControlFlowIntervals

structure LabelPosition where
  label : UInt32
  position : Nat

structure BranchEdge where
  target : UInt32
  source : Nat

structure Interval where
  label : UInt32
  openAt : Nat
  closeAt : Nat
  isLoop : Bool
  deriving DecidableEq

private def branchExtent (edges : List BranchEdge) (label : UInt32) : Option (Nat × Nat) :=
  edges.foldl (fun extent edge =>
    if edge.target == label then
      let (first, last) := extent.getD (edge.source, edge.source)
      some (min first edge.source, max last edge.source)
    else
      extent) none

private def seed (label : LabelPosition) (first last : Nat) : Option Interval :=
  if last > label.position then
    if first < label.position then none
    else some ⟨label.label, label.position, last + 1, true⟩
  else if first < label.position then
    some ⟨label.label, first, label.position, false⟩
  else
    none

private def seedLabel (edges : List BranchEdge) (label : LabelPosition) : Option (Option Interval) :=
  match branchExtent edges label.label with
  | none => some none
  | some (first, last) => (seed label first last).map some

/-- The caller supplies one position per label, using the first KIR definition. -/
private def seedIntervals (labels : List LabelPosition) (edges : List BranchEdge) : Option (List Interval) :=
  labels.filterMapM (seedLabel edges)

-- Only a forward block may widen across the open of a crossing interval.
private def widen (other current : Interval) : Interval :=
  if !current.isLoop && decide (other.openAt < current.openAt ∧
      current.openAt < other.closeAt ∧ other.closeAt < current.closeAt) then
    { current with openAt := other.openAt }
  else
    current

private def widenAcross (others : List Interval) (current : Interval) : Interval :=
  others.foldl (fun interval other => widen other interval) current

private def totalOpen (intervals : List Interval) : Nat :=
  (intervals.map Interval.openAt).sum

private theorem widen_monotone (other current : Interval) :
    (widen other current).openAt ≤ current.openAt ∧
      ((widen other current).openAt = current.openAt → widen other current = current) := by
  unfold widen
  split
  · rename_i crosses
    simp only [Bool.and_eq_true, decide_eq_true_eq] at crosses
    exact ⟨Nat.le_of_lt crosses.2.1, fun equal => (Nat.ne_of_lt crosses.2.1 equal).elim⟩
  · simp

private theorem widenAcross_monotone (others : List Interval) (current : Interval) :
    (widenAcross others current).openAt ≤ current.openAt ∧
      ((widenAcross others current).openAt = current.openAt → widenAcross others current = current) := by
  induction others generalizing current with
  | nil => simp [widenAcross]
  | cons other rest ih =>
    change (widenAcross rest (widen other current)).openAt ≤ current.openAt ∧ _
    have step := widen_monotone other current
    have tail := ih (widen other current)
    refine ⟨Nat.le_trans tail.1 step.1, ?_⟩
    intro equal
    change (widenAcross rest (widen other current)).openAt = current.openAt at equal
    change widenAcross rest (widen other current) = current
    rw [tail.2 (by omega), step.2 (by omega)]

private theorem pass_monotone (others intervals : List Interval) :
    totalOpen (intervals.map (widenAcross others)) ≤ totalOpen intervals ∧
      (totalOpen (intervals.map (widenAcross others)) = totalOpen intervals →
        intervals.map (widenAcross others) = intervals) := by
  induction intervals with
  | nil => simp
  | cons interval rest ih =>
    have step := widenAcross_monotone others interval
    simp only [List.map_cons, totalOpen, List.sum_cons] at *
    refine ⟨by omega, fun equal => ?_⟩
    rw [step.2 (by omega), ih.2 (by omega)]

private def widenPass (intervals : List Interval) : List Interval :=
  intervals.map (widenAcross intervals)

-- Each changing pass strictly decreases the sum of the opening positions.
private def normalize (intervals : List Interval) : List Interval :=
  let next := widenPass intervals
  if next = intervals then intervals else normalize next
termination_by totalOpen intervals
decreasing_by
  have stable := pass_monotone intervals intervals
  change totalOpen (widenPass intervals) < totalOpen intervals
  apply Nat.lt_of_le_of_ne stable.1
  exact fun equal => ‹next ≠ intervals› (stable.2 equal)

private def loops (intervals : List Interval) : List Interval :=
  intervals.filter Interval.isLoop

private theorem widenAcross_preserves_kind (others : List Interval) (interval : Interval) :
    (widenAcross others interval).isLoop = interval.isLoop := by
  induction others generalizing interval with
  | nil => rfl
  | cons other rest ih =>
    change (widenAcross rest (widen other interval)).isLoop = _
    rw [ih]
    unfold widen
    split <;> rfl

private theorem widenAcross_loop (others : List Interval) (interval : Interval)
    (h : interval.isLoop = true) : widenAcross others interval = interval := by
  induction others generalizing interval with
  | nil => rfl
  | cons other rest ih =>
    change widenAcross rest (widen other interval) = _
    simp [widen, h, ih interval h]

private theorem loops_pass (others intervals : List Interval) :
    loops (intervals.map (widenAcross others)) = loops intervals := by
  induction intervals with
  | nil => rfl
  | cons interval rest ih =>
    simp only [List.map_cons, loops, List.filter_cons, widenAcross_preserves_kind] at *
    cases h : interval.isLoop <;> simp [h, ih, widenAcross_loop others interval]

private theorem normalize_preserves_loops (intervals : List Interval) :
    loops (normalize intervals) = loops intervals := by
  rw [normalize]
  split
  · rfl
  · rw [normalize_preserves_loops, widenPass, loops_pass]
termination_by totalOpen intervals
decreasing_by
  have stable := pass_monotone intervals intervals
  apply Nat.lt_of_le_of_ne stable.1
  exact fun equal => ‹widenPass intervals ≠ intervals› (stable.2 equal)

/-- Half-open intervals may be disjoint (including touching) or contain one another. -/
def NestedOrDisjoint (a b : Interval) : Prop :=
  a.closeAt ≤ b.openAt ∨ b.closeAt ≤ a.openAt ∨
    (a.openAt ≤ b.openAt ∧ b.closeAt ≤ a.closeAt) ∨
    (b.openAt ≤ a.openAt ∧ a.closeAt ≤ b.closeAt)

instance (a b : Interval) : Decidable (NestedOrDisjoint a b) :=
  inferInstanceAs (Decidable (_ ∨ _ ∨ _ ∨ _))

def plan (labels : List LabelPosition) (edges : List BranchEdge) : Option (List Interval) := do
  let intervals := normalize (← seedIntervals labels edges)
  if intervals.Pairwise NestedOrDisjoint then some intervals else none

private theorem accepted_plan {labels edges intervals} (accepted : plan labels edges = some intervals) :
    ∃ initial, seedIntervals labels edges = some initial ∧ normalize initial = intervals ∧
      intervals.Pairwise NestedOrDisjoint := by
  unfold plan at accepted
  cases seeded : seedIntervals labels edges with
  | none => simp [seeded] at accepted
  | some initial =>
    rw [seeded] at accepted
    change (if (normalize initial).Pairwise NestedOrDisjoint then some (normalize initial) else none) =
      some intervals at accepted
    split at accepted
    · rename_i nested
      cases accepted
      exact ⟨initial, rfl, rfl, nested⟩
    · contradiction

theorem accepted_intervals_are_nested {labels edges intervals}
    (accepted : plan labels edges = some intervals) : intervals.Pairwise NestedOrDisjoint := by
  obtain ⟨_, _, _, nested⟩ := accepted_plan accepted
  exact nested

private theorem seed_loop_origin {label first last interval}
    (seeded : seed label first last = some interval) (loop : interval.isLoop = true) :
    label.label = interval.label ∧ label.position = interval.openAt := by
  unfold seed at seeded
  split at seeded
  · split at seeded
    · contradiction
    · cases seeded
      exact ⟨rfl, rfl⟩
  · split at seeded <;> cases seeded <;> contradiction

private theorem seeded_loop_origin {labels edges intervals interval}
    (seeded : seedIntervals labels edges = some intervals)
    (member : interval ∈ intervals) (loop : interval.isLoop = true) :
    ∃ label ∈ labels, label.label = interval.label ∧ label.position = interval.openAt := by
  induction labels generalizing intervals with
  | nil =>
    simp [seedIntervals] at seeded
    subst intervals
    simp at member
  | cons label rest ih =>
    unfold seedIntervals at seeded
    rw [List.filterMapM_cons] at seeded
    unfold seedLabel at seeded
    split at seeded
    · change seedIntervals rest edges = some intervals at seeded
      obtain ⟨origin, mem, atHeader⟩ := ih seeded member
      exact ⟨origin, List.mem_cons_of_mem _ mem, atHeader⟩
    · rename_i first last _
      cases head : seed label first last with
      | none => simp [head, bind] at seeded
      | some candidate =>
        rw [head] at seeded
        change (do
          let remaining ← seedIntervals rest edges
          pure (candidate :: remaining)) = some intervals at seeded
        cases tail : seedIntervals rest edges with
        | none => simp [tail, bind] at seeded
        | some remaining =>
          simp [tail, bind, pure] at seeded
          subst intervals
          rcases List.mem_cons.1 member with equal | inTail
          · subst interval
            exact ⟨label, List.mem_cons_self, seed_loop_origin head loop⟩
          · obtain ⟨origin, mem, atHeader⟩ := ih tail inTail
            exact ⟨origin, List.mem_cons_of_mem _ mem, atHeader⟩

theorem accepted_loop_starts_at_label {labels edges intervals interval}
    (accepted : plan labels edges = some intervals)
    (member : interval ∈ intervals) (loop : interval.isLoop = true) :
    ∃ label ∈ labels, label.label = interval.label ∧ label.position = interval.openAt := by
  obtain ⟨initial, seeded, normalized, _⟩ := accepted_plan accepted
  subst intervals
  have inLoops : interval ∈ loops (normalize initial) := List.mem_filter.2 ⟨member, loop⟩
  rw [normalize_preserves_loops] at inLoops
  exact seeded_loop_origin seeded (List.mem_filter.1 inLoops).1 loop

end ParserProofs.WasmControlFlowIntervals
