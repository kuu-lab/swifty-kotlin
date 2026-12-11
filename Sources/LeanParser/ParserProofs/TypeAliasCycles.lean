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
        simp [hb]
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

private theorem closed_not_accessible {graph : Graph} {keep : Nat → Prop}
    (hClosed : closed graph keep) (node : Nat) (kept : keep node) : ¬ Acc (edge graph) node := by
  intro accessible
  induction accessible with
  | intro current _ ih =>
    obtain ⟨next, hEdge, hNext⟩ := hClosed current kept
    exact ih next hEdge hNext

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

private def detectByPeeling (graph : Graph) : List Nat :=
  settle graph graph.size (List.range graph.size)

private theorem peeling_closed (graph : Graph) : closed graph (· ∈ detectByPeeling graph) := by
  exact settle_closed graph _ _ (by simp)

private theorem peeling_iff_not_accessible (graph : Graph) (node : Nat) (valid : node < graph.size) :
    node ∈ detectByPeeling graph ↔ ¬ Acc (edge graph) node := by
  constructor
  · exact closed_not_accessible (peeling_closed graph) node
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

-- Zero marks a survivor. Positive ranks record the order in which sinks were removed.
private def candidateRanks (graph : Graph) : Array Nat := Id.run do
  let size := graph.size
  let mut predecessors := Array.replicate size ([] : List Nat)
  let mut degrees := Array.replicate size 0
  let mut queue := #[]
  for node in [:size] do
    let mut degree := 0
    for target in targets graph node do
      if target < size then
        predecessors := predecessors.modify target (node :: ·)
        degree := degree + 1
    degrees := degrees.setIfInBounds node degree
    if degree == 0 then queue := queue.push node
  let mut ranks := Array.replicate size 0
  for index in [:size] do
    if let some node := queue[index]? then
      ranks := ranks.setIfInBounds node (index + 1)
      for predecessor in predecessors[node]?.getD [] do
        let remaining := (degrees[predecessor]?.getD 0) - 1
        degrees := degrees.setIfInBounds predecessor remaining
        if remaining == 0 then queue := queue.push predecessor
    else
      break
  return ranks

private def rankAt (ranks : Array Nat) (node : Nat) : Nat :=
  ranks[node]?.getD 0

private def validRank (graph : Graph) (ranks : Array Nat) (node : Nat) : Bool :=
  let rank := rankAt ranks node
  if rank == 0 then
    (targets graph node).any fun target => target < graph.size && rankAt ranks target == 0
  else
    (targets graph node).all fun target =>
      target >= graph.size || (0 < rankAt ranks target && rankAt ranks target < rank)

private def validRanks (graph : Graph) (ranks : Array Nat) : Bool :=
  (List.range graph.size).all (validRank graph ranks)

private theorem validRank_at {graph : Graph} {ranks : Array Nat} {node : Nat}
    (checked : validRanks graph ranks = true) (valid : node < graph.size) :
    validRank graph ranks node = true :=
  List.all_eq_true.mp checked node (List.mem_range.mpr valid)

private theorem zeroRanks_closed {graph : Graph} {ranks : Array Nat}
    (checked : validRanks graph ranks = true) :
    closed graph (fun node => node < graph.size ∧ rankAt ranks node = 0) := by
  intro node ⟨valid, hRank⟩
  have h := validRank_at checked valid
  simp [validRank, hRank, List.any_eq_true] at h
  obtain ⟨next, hTarget, hBound, hZero⟩ := h
  exact ⟨next, ⟨hBound, hTarget⟩, hBound, hZero⟩

private theorem positiveRank_accessible {graph : Graph} {ranks : Array Nat}
    (checked : validRanks graph ranks = true) (node : Nat)
    (valid : node < graph.size) (positive : 0 < rankAt ranks node) :
    Acc (edge graph) node := by
  induction node using (measure (rankAt ranks)).wf.induction with
  | h node ih =>
    constructor
    intro next hEdge
    have h := validRank_at checked valid
    simp [validRank, Nat.ne_of_gt positive, List.all_eq_true] at h
    have hNext := h next hEdge.2
    simp [Nat.not_le_of_gt hEdge.1] at hNext
    exact ih next hNext.2 hEdge.1 hNext.1

private theorem verifiedRanks_iff_not_accessible {graph : Graph} {ranks : Array Nat}
    (checked : validRanks graph ranks = true) (node : Nat) (valid : node < graph.size) :
    rankAt ranks node = 0 ↔ ¬ Acc (edge graph) node := by
  constructor
  · intro hRank
    exact closed_not_accessible (zeroRanks_closed checked) node ⟨valid, hRank⟩
  · intro inaccessible
    by_cases hRank : rankAt ranks node = 0
    · exact hRank
    · exact False.elim (inaccessible (positiveRank_accessible checked node valid (Nat.pos_of_ne_zero hRank)))

def detectWithWorklist (graph : Graph) : Option (List Nat) :=
  let ranks := candidateRanks graph
  if validRanks graph ranks then
    some ((List.range graph.size).filter fun node => rankAt ranks node == 0)
  else
    none

def detect (graph : Graph) : List Nat :=
  match detectWithWorklist graph with
  | some cyclic => cyclic
  | none => detectByPeeling graph

theorem detect_iff_not_accessible (graph : Graph) (node : Nat) (valid : node < graph.size) :
    node ∈ detect graph ↔ ¬ Acc (edge graph) node := by
  by_cases checked : validRanks graph (candidateRanks graph) = true
  · simp only [detect, detectWithWorklist, checked, ite_true]
    simpa [List.mem_range, valid] using verifiedRanks_iff_not_accessible checked node valid
  · simpa only [detect, detectWithWorklist, checked, Bool.false_eq_true, ite_false] using
      peeling_iff_not_accessible graph node valid

end ParserProofs.TypeAliasCycles
