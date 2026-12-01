set_option warningAsError true

namespace ParserProofs.TypeAliasCycles

abbrev Graph := Array (List Nat)

def targets (graph : Graph) (node : Nat) : List Nat :=
  graph[node]?.getD []

def edge (graph : Graph) (next node : Nat) : Prop :=
  next < graph.size ∧ next ∈ targets graph node

private def mark (nodes : List Nat) (mask : Array Bool) : Array Bool :=
  match nodes with
  | [] => mask
  | node :: rest => mark rest (mask.setIfInBounds node true)

private theorem mark_lookup (nodes : List Nat) (mask : Array Bool) (node : Nat) :
    (mark nodes mask)[node]? = some true ↔
      (node < mask.size ∧ node ∈ nodes) ∨ mask[node]? = some true := by
  induction nodes generalizing mask with
  | nil => simp [mark]
  | cons head rest ih =>
    rw [mark, ih, Array.size_setIfInBounds, Array.getElem?_setIfInBounds]
    by_cases h : head = node
    · subst head
      by_cases hb : node < mask.size
      · simp [hb]
      · have hm : mask[node]? = none := getElem?_neg _ _ hb
        simp [hb, hm]
    · simp [h, Ne.symm h]

def peel (graph : Graph) (nodes : List Nat) : List Nat :=
  let mask := mark nodes (Array.replicate graph.size false)
  nodes.filter fun node => (targets graph node).any fun next => mask[next]? == some true

theorem mem_peel {graph : Graph} {nodes : List Nat} {node : Nat} :
    node ∈ peel graph nodes ↔ node ∈ nodes ∧ ∃ next, edge graph next node ∧ next ∈ nodes := by
  simp [peel, edge, List.any_eq_true, mark_lookup, Array.getElem?_replicate, and_assoc]
  intro _
  constructor
  · rintro ⟨next, htarget, hbound, hnext⟩
    exact ⟨next, hbound, htarget, hnext⟩
  · rintro ⟨next, hbound, htarget, hnext⟩
    exact ⟨next, htarget, hbound, hnext⟩

def closed (graph : Graph) (keep : Nat → Prop) : Prop :=
  ∀ node, keep node → ∃ next, edge graph next node ∧ keep next

private def settle (graph : Graph) : Nat → List Nat → List Nat
  | 0, nodes => nodes
  | fuel + 1, nodes =>
    let remaining := peel graph nodes
    if remaining.length = nodes.length then nodes else settle graph fuel remaining

private theorem peel_length (graph : Graph) (nodes : List Nat) :
    (peel graph nodes).length ≤ nodes.length :=
  List.length_filter_le _ _

private theorem settle_closed (graph : Graph) (fuel : Nat) (nodes : List Nat)
    (bound : nodes.length ≤ fuel) : closed graph (· ∈ settle graph fuel nodes) := by
  induction fuel generalizing nodes with
  | zero =>
    have nilNodes : nodes = [] := List.length_eq_zero_iff.mp (Nat.eq_zero_of_le_zero bound)
    simp [nilNodes, closed, settle]
  | succ fuel ih =>
    rw [settle]
    split
    · rename_i sameLength
      have unchanged : peel graph nodes = nodes := List.filter_sublist.eq_of_length sameLength
      intro node present
      have peeled : node ∈ peel graph nodes := by rwa [unchanged]
      exact (mem_peel.mp peeled).2
    · rename_i changedLength
      exact ih _ (by have := peel_length graph nodes; omega)

private theorem settle_retains_closed (graph : Graph) (keep : Nat → Prop)
    (hclosed : closed graph keep) (fuel : Nat) (nodes : List Nat)
    (contains : ∀ node, keep node → node ∈ nodes) :
    ∀ node, keep node → node ∈ settle graph fuel nodes := by
  induction fuel generalizing nodes with
  | zero => exact contains
  | succ fuel ih =>
    rw [settle]
    split
    · exact contains
    · apply ih
      intro node kept
      obtain ⟨next, hEdge, hKeep⟩ := hclosed node kept
      exact mem_peel.mpr ⟨contains node kept, next, hEdge, contains next hKeep⟩

def detect (graph : Graph) : List Nat :=
  settle graph graph.size (List.range graph.size)

theorem detect_closed (graph : Graph) : closed graph (· ∈ detect graph) := by
  exact settle_closed graph _ _ (by simp)

theorem detect_iff_not_accessible (graph : Graph) (node : Nat) (valid : node < graph.size) :
    node ∈ detect graph ↔ ¬ Acc (edge graph) node := by
  constructor
  · intro present accessible
    clear valid
    induction accessible with
    | intro current _ ih =>
      obtain ⟨next, hEdge, hNext⟩ := detect_closed graph current present
      exact ih next hEdge hNext
  · intro inaccessible
    classical
    apply settle_retains_closed graph (fun n => n < graph.size ∧ ¬ Acc (edge graph) n)
    · intro current hCurrent
      apply Classical.byContradiction
      intro noNext
      apply hCurrent.2
      constructor
      intro next hEdge
      apply Classical.byContradiction
      intro hNext
      exact noNext ⟨next, hEdge, hEdge.1, hNext⟩
    · intro n hn
      exact List.mem_range.mpr hn.1
    · exact ⟨valid, inaccessible⟩

end ParserProofs.TypeAliasCycles
