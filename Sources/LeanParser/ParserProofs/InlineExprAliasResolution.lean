set_option warningAsError true

/-!
Finite functional alias graphs used while rewriting inline KIR expressions.

Node IDs are compacted by the Swift caller before crossing the FFI boundary, so
the model can use a boolean visitation array rather than a fuel counter. `steps`
stores the successor index, or `steps.size` as the terminal sentinel.
-/

namespace ParserProofs.InlineExprAliasResolution

abbrev StepTable := Array Nat

def successor (steps : StepTable) (node : Nat) : Option Nat :=
  let target := steps[node]?.getD steps.size
  if target < steps.size then some target else none

private theorem mark_decreases {visited : Array Bool} {node : Nat}
    (bound : node < visited.size) (unseen : visited[node] = false) :
    (visited.set node true).count false < visited.count false := by
  have positive : 1 ≤ visited.count false := by
    simpa only [unseen, beq_self_eq_true, ite_true] using Array.boole_getElem_le_count (a := false) bound
  rw [Array.count_set bound]
  change visited.count false - (if (visited[node] == false) then 1 else 0) + 0 < visited.count false
  simp only [unseen, beq_self_eq_true, ite_true, Nat.add_zero]
  omega

/-- Follows a functional alias graph. Re-entering any already visited node
returns that node; a missing or self successor returns the current node. -/
def walk (steps : StepTable) (current : Nat) (visited : Array Bool) : Nat :=
  if bound : current < visited.size then
    if unseen : visited[current] = false then
      let marked := visited.set current true
      match successor steps current with
      | none => current
      | some next =>
        if next = current then current else walk steps next marked
    else
      current
  else
    current
termination_by visited.count false
decreasing_by
  exact mark_decreases bound unseen

def resolve (steps : StepTable) (start : Nat) : Nat :=
  walk steps start (Array.replicate steps.size false)

private def Marked (visited : Array Bool) (node : Nat) : Prop :=
  visited[node]? = some true

private theorem marked_set {visited : Array Bool} {node other : Nat}
    (bound : node < visited.size) :
    Marked (visited.set node true) other ↔ other = node ∨ Marked visited other := by
  by_cases equal : other = node
  · subst other
    simp [Marked, bound]
  · simp [Marked, Array.getElem?_set_ne bound (Ne.symm equal), equal]

private theorem successor_some_bound {steps : StepTable} {node next : Nat}
    (edge : successor steps node = some next) : next < steps.size := by
  simp [successor] at edge
  exact edge.2 ▸ edge.1

private theorem unseen_of_unmarked {visited : Array Bool} {node : Nat}
    (bound : node < visited.size) (fresh : ¬ Marked visited node) :
    visited[node] = false := by
  cases value : visited[node]
  · rfl
  · have marked : Marked visited node := by
      simpa [Marked, bound] using value
    exact False.elim (fresh marked)

/-- A terminal path whose next node has never been seen before. `seen0` is the
precise prefix accumulated by the walker, so a terminal derivation cannot pass
through a repeated node. -/
inductive CleanTerminal (steps : StepTable) : (Nat → Prop) → Nat → Nat → Prop where
  | terminal {seen0 : Nat → Prop} (node : Nat) : successor steps node = none → CleanTerminal steps seen0 node node
  | step {seen0 : Nat → Prop} (node next terminal : Nat) :
      successor steps node = some next →
      next ≠ node →
      ¬ seen0 next →
      CleanTerminal steps (fun prior => prior = node ∨ seen0 prior) next terminal →
      CleanTerminal steps seen0 node terminal

private theorem walk_follows_clean_terminal_aux {steps : StepTable} {seen : Nat → Prop}
    {current terminal : Nat} (path : CleanTerminal steps seen current terminal) :
    ∀ visited : Array Bool,
      seen = Marked visited →
      current < visited.size →
      visited.size = steps.size →
      ¬ seen current →
      walk steps current visited = terminal := by
  induction path with
  | terminal node edgeNone =>
      intro visited seenEq bound sizeEq fresh
      rw [seenEq] at fresh
      have unseen := unseen_of_unmarked bound fresh
      rw [walk]
      simp [bound, unseen, edgeNone]
  | step node next terminalNode edge hne freshNext subpath ih =>
      intro visited seenEq bound sizeEq freshCurrent
      rw [seenEq] at freshCurrent freshNext
      have unseen := unseen_of_unmarked bound freshCurrent
      rw [walk]
      simp [bound, unseen, edge, hne]
      have nextInSteps := successor_some_bound edge
      have nextBound : next < (visited.set node true).size := by
        simpa [Array.size_set, sizeEq] using nextInSteps
      have markedEq :
          (fun prior => prior = node ∨ Marked visited prior) = Marked (visited.set node true) := by
        funext prior
        exact propext (marked_set bound).symm
      rw [seenEq] at ih
      have freshNextRecursive : ¬ (fun prior => prior = node ∨ Marked visited prior) next := by
        intro prior
        rcases prior with equal | old
        · exact hne equal
        · exact freshNext old
      exact ih (visited.set node true) markedEq nextBound (by simp [Array.size_set, sizeEq]) freshNextRecursive

/-- A cycle path in first-revisit order. `revisit` is the first node that is
already in the traversal prefix; `self` is the one-node cycle case. -/
inductive CleanCycle (steps : StepTable) : (Nat → Prop) → Nat → Nat → Prop where
  | revisit {seen0 : Nat → Prop} (node : Nat) :
      seen0 node → CleanCycle steps seen0 node node
  | self {seen0 : Nat → Prop} (node : Nat) :
      ¬ seen0 node → successor steps node = some node → CleanCycle steps seen0 node node
  | step {seen0 : Nat → Prop} (node next repeated : Nat) :
      ¬ seen0 node →
      successor steps node = some next →
      next ≠ node →
      CleanCycle steps (fun prior => prior = node ∨ seen0 prior) next repeated →
      CleanCycle steps seen0 node repeated

private theorem walk_follows_clean_cycle_aux {steps : StepTable} {seen : Nat → Prop}
    {current repeated : Nat} (path : CleanCycle steps seen current repeated) :
    ∀ visited : Array Bool,
      seen = Marked visited →
      current < visited.size →
      visited.size = steps.size →
      walk steps current visited = repeated := by
  induction path with
  | revisit node wasSeen =>
      intro visited seenEq bound sizeEq
      rw [seenEq] at wasSeen
      have seenTrue : visited[node] = true := by
        simpa [Marked, bound] using wasSeen
      rw [walk]
      simp [bound, seenTrue]
  | self node fresh edge =>
      intro visited seenEq bound sizeEq
      rw [seenEq] at fresh
      have unseen := unseen_of_unmarked bound fresh
      rw [walk]
      simp [bound, unseen, edge]
  | step node next repeatedNode fresh edge hne subpath ih =>
      intro visited seenEq bound sizeEq
      rw [seenEq] at fresh
      have unseen := unseen_of_unmarked bound fresh
      rw [walk]
      simp [bound, unseen, edge, hne]
      have nextInSteps := successor_some_bound edge
      have nextBound : next < (visited.set node true).size := by
        simpa [Array.size_set, sizeEq] using nextInSteps
      rw [seenEq] at ih
      have markedEq :
          (fun prior => prior = node ∨ Marked visited prior) = Marked (visited.set node true) := by
        funext prior
        exact propext (marked_set bound).symm
      exact ih (visited.set node true) markedEq nextBound (by simp [Array.size_set, sizeEq])

/-- Following a finite path into a cycle returns the first node revisited by
the traversal. -/
theorem resolve_follows_clean_cycle (steps : StepTable) (start repeated : Nat)
    (bound : start < steps.size)
    (path : CleanCycle steps (fun _ => False) start repeated) :
    resolve steps start = repeated := by
  unfold resolve
  have emptyMarked : (fun _ : Nat => False) = Marked (Array.replicate steps.size false) := by
    funext node
    by_cases h : node < steps.size <;> exact propext (by simp [Marked, h])
  exact walk_follows_clean_cycle_aux path (Array.replicate steps.size false)
    emptyMarked (by simpa using bound) (by simp)

/-- A clean finite path to a missing successor resolves to that terminal node. -/
theorem resolve_follows_clean_terminal (steps : StepTable) (start terminal : Nat)
    (bound : start < steps.size)
    (path : CleanTerminal steps (fun _ => False) start terminal) :
    resolve steps start = terminal := by
  unfold resolve
  have emptyMarked : (fun _ : Nat => False) = Marked (Array.replicate steps.size false) := by
    funext node
    by_cases h : node < steps.size <;> exact propext (by simp [Marked, h])
  exact walk_follows_clean_terminal_aux path (Array.replicate steps.size false)
    emptyMarked (by simpa using bound) (by simp) (by simp)

theorem resolve_terminal_immediately (steps : StepTable) (start : Nat)
    (terminal : successor steps start = none) :
    resolve steps start = start := by
  unfold resolve
  rw [walk]
  by_cases bound : start < steps.size
  · simp [bound, terminal]
  · simp [bound]

theorem resolve_self_alias_immediately (steps : StepTable) (start : Nat)
    (self : successor steps start = some start) :
    resolve steps start = start := by
  unfold resolve
  rw [walk]
  by_cases bound : start < steps.size
  · simp [bound, self]
  · have outside : steps[start]? = none := getElem?_neg _ _ bound
    simp [successor, outside] at self

example : resolve #[1, 2] 0 = 1 := by
  native_decide

-- A long acyclic chain ends at its terminal successor.
example : resolve #[1, 2, 3, 4, 5, 6, 7, 8, 9] 0 = 8 := by
  native_decide

-- A two-node cycle first revisits whichever node started the walk.
example : resolve #[1, 0] 0 = 0 := by
  native_decide

example : resolve #[1, 0] 1 = 1 := by
  native_decide

-- A tail enters a three-node cycle, whose first repeated member is the entry.
example : resolve #[1, 2, 3, 1, 4] 0 = 1 := by
  native_decide

example : resolve #[1, 2, 3, 1, 4] 2 = 2 := by
  native_decide

end ParserProofs.InlineExprAliasResolution
