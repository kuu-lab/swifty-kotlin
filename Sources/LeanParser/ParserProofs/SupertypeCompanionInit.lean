namespace ParserProofs.SupertypeCompanionInit

inductive Kind where
  | other
  | classLike
  | interface
  deriving BEq, Inhabited

structure Nominal where
  kind : Kind
  hasCompanion : Bool
  abstractMembers : List Bool
  supertypes : List Nat
  deriving Inhabited

abbrev Graph := Array Nominal

private def companionIsDependency (node : Nominal) : Bool :=
  node.hasCompanion && (node.kind == .classLike ||
    (node.kind == .interface && node.abstractMembers.contains false))

private def orderedSupertypes (graph : Graph) (any : Nat) (includeClasses : Bool)
    (supertypes : List Nat) : List Nat :=
  let interfaces := supertypes.filter fun target => (graph[target]?.getD default).kind == .interface
  if includeClasses then
    let classes := supertypes.filter fun target =>
      target != any && (graph[target]?.getD default).kind == .classLike
    classes ++ interfaces
  else
    interfaces

private def successors (graph : Graph) (any node : Nat) : List Nat :=
  let info := graph[node]?.getD default
  if companionIsDependency info then []
  else orderedSupertypes graph any (info.kind == .classLike) info.supertypes

private theorem mark_decreases {visited : Array Bool} {node : Nat}
    (bound : node < visited.size) (unseen : visited[node] = false) :
    (visited.set node true).count false < visited.count false := by
  have positive : 1 ≤ visited.count false := by
    simpa only [unseen, beq_self_eq_true, if_true] using
      Array.boole_getElem_le_count (a := false) bound
  rw [Array.count_set bound]
  change visited.count false - (if (visited[node] == false) then 1 else 0) + 0 < visited.count false
  simp only [unseen, beq_self_eq_true, if_true, Nat.add_zero]
  omega

private def visit (graph : Graph) (any : Nat) (pending : List Nat)
    (visited : Array Bool) : List Nat :=
  match pending with
  | [] => []
  | node :: rest =>
    if bound : node < visited.size then
      if unseen : visited[node] = false then
        node :: visit graph any (successors graph any node ++ rest) (visited.set node true)
      else
        visit graph any rest visited
    else
      visit graph any rest visited
termination_by (visited.count false, pending.length)
decreasing_by
  · exact Prod.Lex.left _ _ (mark_decreases bound unseen)
  · exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.right _ (by simp)

private theorem visit_nodup (graph : Graph) (any : Nat) (pending : List Nat)
    (visited : Array Bool) :
    (visit graph any pending visited).Nodup ∧
      ∀ node ∈ visit graph any pending visited, visited[node]? = some false := by
  fun_induction visit with
  | case1 visited => simp [visit]
  | case2 visited node rest bound unseen ih =>
    rw [visit, dif_pos bound, dif_pos unseen, List.nodup_cons]
    have nodeMarked : (visited.set node true)[node]? = some true := by simp [bound]
    refine ⟨⟨fun h => by simpa [nodeMarked] using ih.2 node h, ih.1⟩, ?_⟩
    intro other membership
    rcases List.mem_cons.mp membership with rfl | inTail
    · simp [bound, unseen]
    · by_cases same : other = node
      · subst other
        simpa [nodeMarked] using ih.2 node inTail
      · simpa [Array.getElem?_set_ne bound (Ne.symm same)] using ih.2 other inTail
  | case3 visited node rest bound seen ih =>
    simpa only [visit, dif_pos bound, dif_neg seen] using ih
  | case4 visited node rest bound ih =>
    simpa only [visit, dif_neg bound] using ih

def plan (graph : Graph) (any : Nat) : List Nat :=
  let roots := orderedSupertypes graph any true (graph[0]?.getD default).supertypes
  let order := visit graph any roots (Array.replicate graph.size false)
  order.filter fun node => companionIsDependency (graph[node]?.getD default)

theorem plan_nodup (graph : Graph) (any : Nat) : (plan graph any).Nodup := by
  unfold plan
  exact List.Pairwise.sublist List.filter_sublist (visit_nodup ..).1

theorem plan_empty (any : Nat) : plan #[] any = [] := by
  simp [plan, orderedSupertypes, visit, default]

end ParserProofs.SupertypeCompanionInit
