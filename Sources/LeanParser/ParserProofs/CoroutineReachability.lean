namespace ParserProofs.CoroutineReachability

abbrev Graph := Array (List Nat)

def successors (graph : Graph) (block : Nat) : List Nat :=
  graph[block]?.getD []

inductive Reachable (graph : Graph) : Nat → Prop where
  | entry : 0 < graph.size → Reachable graph 0
  | edge : Reachable graph source → target ∈ successors graph source →
      target < graph.size → Reachable graph target

private def Marked (visited : Array Bool) (block : Nat) : Prop :=
  visited[block]? = some true

private def Covered (pending : List Nat) (visited : Array Bool) (block : Nat) : Prop :=
  Marked visited block ∨ block ∈ pending

theorem mark_decreases {visited : Array Bool} {block : Nat}
    (bound : block < visited.size) (unseen : visited[block] = false) :
    (visited.set block true).count false < visited.count false := by
  have positive : 1 ≤ visited.count false := by
    simpa only [unseen, beq_self_eq_true, if_true] using Array.boole_getElem_le_count (a := false) bound
  rw [Array.count_set bound]
  change visited.count false - (if (visited[block] == false) then 1 else 0) + 0 < visited.count false
  simp only [unseen, beq_self_eq_true, if_true, Nat.add_zero]
  omega

-- Expanding a block removes one false mark. Skipping a repeat removes one work item.
private def visit (graph : Graph) (accepts : Nat → Bool) (pending : List Nat)
    (visited : Array Bool) : Array Bool × Option Nat :=
  match pending with
  | [] => (visited, none)
  | block :: rest =>
    if bound : block < visited.size then
      if unseen : visited[block] = false then
        if accepts block then
          (visited, some block)
        else
          visit graph accepts (successors graph block ++ rest) (visited.set block true)
      else
        visit graph accepts rest visited
    else
      visit graph accepts rest visited
termination_by (visited.count false, pending.length)
decreasing_by
  · exact Prod.Lex.left _ _ (mark_decreases bound unseen)
  · exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.right _ (by simp)

private structure Invariant (graph : Graph) (pending : List Nat) (visited : Array Bool) : Prop where
  size : visited.size = graph.size
  entry : 0 < graph.size → Covered pending visited 0
  sound : ∀ {block}, Covered pending visited block → block < graph.size → Reachable graph block
  closed : ∀ {source target}, Marked visited source → target ∈ successors graph source →
    target < graph.size → Covered pending visited target

private theorem marked_set {visited : Array Bool} {block other : Nat}
    (bound : block < visited.size) :
    Marked (visited.set block true) other ↔ other = block ∨ Marked visited other := by
  by_cases equal : other = block
  · subst other
    simp [Marked, bound]
  · simp [Marked, Array.getElem?_set_ne bound (Ne.symm equal), equal]

private theorem Invariant.expand {graph : Graph} {block : Nat} {rest : List Nat} {visited : Array Bool}
    (inv : Invariant graph (block :: rest) visited) (bound : block < visited.size) :
    Invariant graph (successors graph block ++ rest) (visited.set block true) := by
  have advance {other : Nat} (covered : Covered (block :: rest) visited other) :
      Covered (successors graph block ++ rest) (visited.set block true) other := by
    simp only [Covered, marked_set bound, List.mem_cons, List.mem_append] at *
    rcases covered with marked | equal | pending
    · exact Or.inl (Or.inr marked)
    · exact Or.inl (Or.inl equal)
    · exact Or.inr (Or.inr pending)
  have reached : Reachable graph block :=
    inv.sound (Or.inr (by simp)) (inv.size ▸ bound)
  refine ⟨by simpa using inv.size, fun h => advance (inv.entry h), ?_, ?_⟩
  · intro other covered valid
    simp only [Covered, marked_set bound, List.mem_append] at covered
    rcases covered with (equal | marked) | edge | pending
    · exact equal ▸ reached
    · exact inv.sound (Or.inl marked) valid
    · exact .edge reached edge valid
    · exact inv.sound (Or.inr (List.mem_cons_of_mem _ pending)) valid
  · intro source target marked edge valid
    rcases (marked_set bound).mp marked with equal | old
    · exact Or.inr (List.mem_append_left _ (equal ▸ edge))
    · exact advance (inv.closed old edge valid)

private theorem Invariant.skip {graph : Graph} {block : Nat} {rest : List Nat} {visited : Array Bool}
    (inv : Invariant graph (block :: rest) visited)
    (already : block < graph.size → Marked visited block) : Invariant graph rest visited := by
  have discard {other : Nat} (valid : other < graph.size)
      (covered : Covered (block :: rest) visited other) : Covered rest visited other := by
    rcases covered with marked | pending
    · exact Or.inl marked
    · rcases List.mem_cons.mp pending with equal | tail
      · exact Or.inl (equal ▸ already (equal ▸ valid))
      · exact Or.inr tail
  refine ⟨inv.size, fun h => discard h (inv.entry h), ?_, ?_⟩
  · intro other covered valid
    rcases covered with marked | pending
    · exact inv.sound (Or.inl marked) valid
    · exact inv.sound (Or.inr (List.mem_cons_of_mem _ pending)) valid
  · intro source target marked edge valid
    exact discard valid (inv.closed marked edge valid)

private theorem visit_invariant (graph : Graph) (pending : List Nat) (visited : Array Bool) :
    Invariant graph pending visited → Invariant graph [] (visit graph (fun _ => false) pending visited).1 := by
  fun_induction visit with
  | case1 visited => simpa only [visit] using id
  | case2 visited block rest bound unseen matched =>
    simp at matched
  | case3 visited block rest bound unseen _ ih =>
    intro inv
    simpa only [visit, dif_pos bound, dif_pos unseen, Bool.false_eq_true, if_false] using
      ih (inv.expand bound)
  | case4 visited block rest bound seen ih =>
    intro inv
    rw [visit, dif_pos bound, dif_neg seen]
    have marked := Bool.of_not_eq_false seen
    exact ih (inv.skip (fun _ => by simpa [Marked, bound] using marked))
  | case5 visited block rest bound ih =>
    intro inv
    rw [visit, dif_neg bound]
    exact ih (inv.skip (fun valid => (bound (inv.size.symm ▸ valid)).elim))

private theorem visit_selected (graph : Graph) (accepts : Nat → Bool) (pending : List Nat)
    (visited : Array Bool) (selected : Nat) :
    Invariant graph pending visited →
    (visit graph accepts pending visited).2 = some selected →
    Reachable graph selected ∧ accepts selected = true := by
  fun_induction visit with
  | case1 visited => simp [visit]
  | case2 visited block rest bound unseen accepted =>
    intro inv found
    have equal : block = selected := by
      simpa [visit, bound, unseen, accepted] using found
    subst selected
    exact ⟨inv.sound (Or.inr (by simp)) (inv.size ▸ bound), accepted⟩
  | case3 visited block rest bound unseen rejected ih =>
    intro inv found
    exact ih (inv.expand bound) (by simpa [visit, bound, unseen, rejected] using found)
  | case4 visited block rest bound seen ih =>
    intro inv found
    have marked := Bool.of_not_eq_false seen
    exact ih (inv.skip (fun _ => by simpa [Marked, bound] using marked))
      (by simpa [visit, bound, seen] using found)
  | case5 visited block rest bound ih =>
    intro inv found
    exact ih (inv.skip (fun valid => (bound (inv.size.symm ▸ valid)).elim))
      (by simpa [visit, bound] using found)

private def initial (graph : Graph) : Array Bool :=
  Array.replicate graph.size false

private theorem initial_invariant (graph : Graph) : Invariant graph [0] (initial graph) := by
  refine ⟨by simp [initial], fun _ => Or.inr (by simp), ?_, ?_⟩
  · intro block covered valid
    rcases covered with marked | pending
    · simp [Marked, initial, valid] at marked
    · have equal : block = 0 := by simpa using pending
      subst block
      exact .entry valid
  · intro source target marked
    by_cases valid : source < graph.size <;> simp [Marked, initial, valid] at marked

def firstDepthFirstMatch (graph : Graph) (accepts : Nat → Bool) : Option Nat :=
  (visit graph accepts [0] (initial graph)).2

theorem firstDepthFirstMatch_selected {graph : Graph} {accepts : Nat → Bool} {selected : Nat}
    (found : firstDepthFirstMatch graph accepts = some selected) :
    Reachable graph selected ∧ accepts selected = true :=
  visit_selected graph accepts [0] (initial graph) selected (initial_invariant graph) found

def reachableMask (graph : Graph) (roots : List Nat) : Array Bool :=
  (visit graph (fun _ => false) roots (initial graph)).1


-- Resume labels follow the original CFG numbering.
def blockOrder (graph : Graph) : List Nat :=
  let visited := reachableMask graph [0]
  (List.range graph.size).filter fun block => visited[block]?.getD false

theorem mem_blockOrder {graph : Graph} {block : Nat} : block ∈ blockOrder graph ↔ Reachable graph block := by
  have inv := visit_invariant graph [0] (initial graph) (initial_invariant graph)
  have mark_iff {i : Nat} (valid : i < graph.size) :
      (reachableMask graph [0])[i]?.getD false = true ↔
      Marked (reachableMask graph [0]) i := by
    simp [Marked, show i < (reachableMask graph [0]).size from inv.size.symm ▸ valid]
  simp only [blockOrder, reachableMask, List.mem_filter, List.mem_range]
  constructor
  · rintro ⟨valid, mark⟩
    exact inv.sound (Or.inl ((mark_iff valid).mp mark)) valid
  · intro reached
    have closed {i : Nat} (h : Reachable graph i) :
        i < graph.size ∧ Marked (reachableMask graph [0]) i := by
      induction h with
      | entry valid => exact ⟨valid, by simpa [Covered] using inv.entry valid⟩
      | edge _ edge valid ih => exact ⟨valid, by simpa [Covered] using inv.closed ih.2 edge valid⟩
    obtain ⟨valid, marked⟩ := closed reached
    exact ⟨valid, (mark_iff valid).mpr marked⟩

theorem blockOrder_sorted (graph : Graph) : (blockOrder graph).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem blockOrder_nodup (graph : Graph) : (blockOrder graph).Nodup :=
  (blockOrder_sorted graph).imp Nat.ne_of_lt

theorem blockOrder_empty : blockOrder #[] = [] := rfl

end ParserProofs.CoroutineReachability
