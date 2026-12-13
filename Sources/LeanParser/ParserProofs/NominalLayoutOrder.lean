import Std.Data.HashSet.Lemmas

namespace ParserProofs.NominalLayoutOrder

inductive IssueKind where
  | cycle | depth | count
  deriving Inhabited, BEq, Repr

structure Result where
  order : List Nat
  issues : List (IssueKind × Nat)
  limitReached : Bool
  deriving BEq, Repr

private structure Frame where
  node : Nat
  pending : List Nat

private structure State where
  roots : List Nat
  remaining : Nat
  stack : List Frame := []
  depth : Nat := 0
  active : Std.HashSet Nat := {}
  finished : Std.HashSet Nat := {}
  order : List Nat := []
  issues : List (IssueKind × Nat) := []
  cycleTargets : Std.HashSet Nat := {}
  depthReported : Bool := false
  countReported : Bool := false

private def State.hasReported (s : State) (kind : IssueKind) (target : Nat) : Bool :=
  match kind with
  | .cycle => s.cycleTargets.contains target
  | .depth => s.depthReported
  | .count => s.countReported

private def State.report (s : State) (kind : IssueKind) (target : Nat) : State :=
  if s.hasReported kind target then s
  else
    let reported := { s with issues := (kind, target) :: s.issues }
    match kind with
    | .cycle => { reported with cycleTargets := s.cycleTargets.insert target }
    | .depth => { reported with depthReported := true }
    | .count => { reported with countReported := true }

@[inline] private def notify [Monad m] (emit : IssueKind → Nat → m Unit)
    (s : State) (kind : IssueKind) (target : Nat) : m Unit :=
  if s.hasReported kind target then pure () else emit kind target

@[simp] private theorem report_remaining (s : State) (kind : IssueKind) (node : Nat) :
    (s.report kind node).remaining = s.remaining := by
  cases kind <;> simp only [State.report] <;> split <;> rfl

@[simp] private theorem report_roots (s : State) (kind : IssueKind) (node : Nat) :
    (s.report kind node).roots = s.roots := by
  cases kind <;> simp only [State.report] <;> split <;> rfl

@[simp] private theorem report_stack (s : State) (kind : IssueKind) (node : Nat) :
    (s.report kind node).stack = s.stack := by
  cases kind <;> simp only [State.report] <;> split <;> rfl

private def State.push (s : State) (node : Nat) (parents : List Nat) : State :=
  { s with
    remaining := s.remaining - 1
    stack := ⟨node, parents⟩ :: s.stack
    depth := s.depth + 1
    active := s.active.insert node }

private def State.finish (s : State) (node : Nat) (rest : List Frame) : State :=
  { s with
    stack := rest
    depth := s.depth - 1
    active := s.active.erase node
    finished := s.finished.insert node
    order := node :: s.order }

private def stackWork : List Frame → Nat
  | [] => 0
  | frame :: rest => frame.pending.length + 1 + stackWork rest

-- A push spends one visit from the budget. Other steps remove one root,
-- one edge, or one frame, even when the graph contains cycles.
@[specialize] private def walk [Monad m] (parents : Nat → m (List Nat))
    (emit : IssueKind → Nat → m Unit) (maxDepth : Nat) (s : State) : m State := do
  match _hs : s.stack with
  | [] =>
    match _hr : s.roots with
    | [] => pure s
    | node :: rest =>
      let next := { s with roots := rest }
      if s.finished.contains node then
        walk parents emit maxDepth next
      else if _h : s.remaining = 0 then
        notify emit s .count node
        pure (s.report .count node)
      else
        let supers ← parents node
        walk parents emit maxDepth (next.push node supers)
  | frame :: rest =>
    match _hp : frame.pending with
    | [] => walk parents emit maxDepth (s.finish frame.node rest)
    | parent :: siblings =>
      let next := { s with stack := { frame with pending := siblings } :: rest }
      if s.active.contains parent then
        notify emit s .cycle parent
        walk parents emit maxDepth (next.report .cycle parent)
      else if s.finished.contains parent then
        walk parents emit maxDepth next
      else if s.depth ≥ maxDepth then
        notify emit s .depth parent
        walk parents emit maxDepth (next.report .depth parent)
      else if _h : s.remaining = 0 then
        notify emit s .count parent
        walk parents emit maxDepth (next.report .count parent)
      else
        let supers ← parents parent
        -- Keep the edge pending until the parent is finished.
        walk parents emit maxDepth (s.push parent supers)
termination_by (s.remaining, s.roots.length + stackWork s.stack)
decreasing_by
  all_goals try simp only [report_remaining, report_roots, report_stack]
  all_goals
    first
    | apply Prod.Lex.left
      simp [State.push] <;> omega
    | apply Prod.Lex.right
      simp_all [State.finish, stackWork] <;> omega

-- The same traversal runs with a pure graph or a provider that loads each
-- adjacency list only when its node is first visited.
@[specialize] def planWith [Monad m] (parents : Nat → m (List Nat))
    (emit : IssueKind → Nat → m Unit) (roots : List Nat) (maxDepth maxTypes : Nat) : m Result := do
  let result ← walk parents emit maxDepth { roots := roots, remaining := maxTypes }
  return ⟨result.order.reverse, result.issues.reverse, result.depthReported || result.countReported⟩

def plan (parents : Nat → List Nat) (roots : List Nat) (maxDepth maxTypes : Nat) : Result :=
  planWith (m := Id) parents (fun _ _ => ()) roots maxDepth maxTypes

/-- Reachability along child-to-parent edges, including the zero-length path. -/
inductive Reaches (parents : Nat → List Nat) : Nat → Nat → Prop where
  | refl (node : Nat) : Reaches parents node node
  | extend {child via parent : Nat} :
      Reaches parents child via → parent ∈ parents via → Reaches parents child parent

private def State.limited (s : State) : Prop := s.depthReported = true ∨ s.countReported = true

private def Resolved (parents : Nat → List Nat) (limited : Prop) (done : List Nat)
    (node parent : Nat) : Prop :=
  parent ∈ done ∨ Reaches parents parent node ∨ limited

private def Ordered (parents : Nat → List Nat) (limited : Prop) : List Nat → Prop
  | [] => True
  | node :: earlier => Ordered parents limited earlier ∧
      ∀ parent ∈ parents node, Resolved parents limited earlier node parent

private structure Valid (parents : Nat → List Nat) (s : State) : Prop where
  finished : ∀ node, s.finished.contains node = true ↔ node ∈ s.order
  active : ∀ node, s.active.contains node = true ↔ node ∈ s.stack.map Frame.node
  distinct : (s.stack.map Frame.node ++ s.order).Nodup
  chain : s.stack.Pairwise (fun newer older => Reaches parents older.node newer.node)
  pendingEdges : ∀ frame ∈ s.stack, ∀ parent ∈ frame.pending, parent ∈ parents frame.node
  accounted : ∀ frame ∈ s.stack, ∀ parent ∈ parents frame.node,
    parent ∈ frame.pending ∨ Resolved parents s.limited s.order frame.node parent
  ordered : Ordered parents s.limited s.order

private theorem Ordered.weaken {parents : Nat → List Nat} {a b : Prop}
    (h : a → b) {order : List Nat} (ok : Ordered parents a order) :
    Ordered parents b order := by
  induction order with
  | nil => trivial
  | cons node rest ih =>
    exact ⟨ih ok.1, fun p hp => (ok.2 p hp).imp_right (Or.imp_right h)⟩

private theorem Valid.report {parents : Nat → List Nat} {s : State}
    (ok : Valid parents s) (kind : IssueKind) (node : Nat) :
    Valid parents (s.report kind node) := by
  cases kind <;> simp only [State.report] <;> split
  all_goals first | exact ok | skip
  all_goals
    refine ⟨ok.finished, ok.active, ok.distinct, ok.chain, ok.pendingEdges, ?_, ?_⟩
    · intro frame hf parent hp
      exact (ok.accounted frame hf parent hp).imp_right
        (Or.imp_right (Or.imp_right (by simp [State.limited])))
    · exact ok.ordered.weaken (by simp [State.limited])

private theorem Valid.push {parents : Nat → List Nat} {s : State}
    (ok : Valid parents s) (node : Nat)
    (fresh : ¬s.active.contains node = true) (unfinished : ¬s.finished.contains node = true)
    (above : ∀ frame ∈ s.stack, Reaches parents frame.node node) :
    Valid parents (s.push node (parents node)) := by
  refine ⟨ok.finished, ?_, ?_, ?_, ?_, ?_, ok.ordered⟩
  · intro other
    simp [State.push, ok.active, Eq.comm (a := node)]
  · simpa [State.push, List.nodup_cons, ← ok.active, ← ok.finished, fresh, unfinished]
      using ok.distinct
  · simpa [State.push, List.pairwise_cons] using And.intro above ok.chain
  · intro frame hf parent hp
    simp only [State.push, List.mem_cons] at hf
    rcases hf with rfl | hf
    · exact hp
    · exact ok.pendingEdges frame hf parent hp
  · intro frame hf parent hp
    simp only [State.push, List.mem_cons] at hf
    rcases hf with rfl | hf
    · exact Or.inl hp
    · exact ok.accounted frame hf parent hp

private theorem Valid.finish {parents : Nat → List Nat} {s : State}
    (ok : Valid parents s) (frame : Frame) (rest : List Frame)
    (hs : s.stack = frame :: rest) (hp : frame.pending = []) :
    Valid parents (s.finish frame.node rest) := by
  have distinct := ok.distinct
  rw [hs] at distinct
  have fresh : frame.node ∉ rest.map Frame.node ++ s.order := (List.nodup_cons.mp distinct).1
  refine ⟨?_, ?_, ?_, (List.pairwise_cons.mp (hs ▸ ok.chain)).2, ?_, ?_, ?_⟩
  · intro other
    simp [State.finish, ok.finished, Eq.comm (a := frame.node)]
  · intro other
    have h := ok.active other
    simp only [hs, List.map_cons, List.mem_cons] at h
    have hn : frame.node ∉ rest.map Frame.node := fun hm => fresh (List.mem_append_left _ hm)
    by_cases he : other = frame.node
    · subst other
      simp [State.finish, hn]
    · simp [State.finish, h, he, Ne.symm he]
  · exact (List.perm_middle (a := frame.node)).symm.nodup distinct
  · intro f hf parent hparent
    exact ok.pendingEdges f (hs ▸ List.mem_cons_of_mem _ hf) parent hparent
  · intro f hf parent hparent
    exact (ok.accounted f (hs ▸ List.mem_cons_of_mem _ hf) parent hparent).imp_right
      (Or.imp_left (List.mem_cons_of_mem _))
  · refine ⟨ok.ordered, ?_⟩
    intro parent hparent
    have h := ok.accounted frame (hs ▸ List.mem_cons_self ..) parent hparent
    simp [hp] at h
    exact h

private theorem Valid.dropEdge {parents : Nat → List Nat} {s : State}
    (ok : Valid parents s) (frame : Frame) (rest : List Frame) (parent : Nat)
    (siblings : List Nat) (hs : s.stack = frame :: rest) (hp : frame.pending = parent :: siblings)
    (resolved : Resolved parents s.limited s.order frame.node parent) :
    Valid parents {s with stack := { frame with pending := siblings } :: rest} := by
  refine ⟨ok.finished, ?_, ?_, ?_, ?_, ?_, ok.ordered⟩
  · simpa [hs] using ok.active
  · simpa [hs] using ok.distinct
  · simpa [hs, List.pairwise_cons] using ok.chain
  · intro f hf p hparent
    simp only [List.mem_cons] at hf
    rcases hf with rfl | hf
    · exact ok.pendingEdges frame (hs ▸ List.mem_cons_self ..) p
        (hp ▸ List.mem_cons_of_mem _ hparent)
    · exact ok.pendingEdges f (hs ▸ List.mem_cons_of_mem _ hf) p hparent
  · intro f hf p hparent
    simp only [List.mem_cons] at hf
    rcases hf with rfl | hf
    · have h := ok.accounted frame (hs ▸ List.mem_cons_self ..) p hparent
      simp only [hp, List.mem_cons] at h
      rcases h with (rfl | h) | h
      · exact Or.inr resolved
      · exact Or.inl h
      · exact Or.inr h
    · exact ok.accounted f (hs ▸ List.mem_cons_of_mem _ hf) p hparent

private theorem Valid.withRoots {parents : Nat → List Nat} {s : State}
    (ok : Valid parents s) (roots : List Nat) : Valid parents { s with roots := roots } :=
  ⟨ok.finished, ok.active, ok.distinct, ok.chain, ok.pendingEdges, ok.accounted, ok.ordered⟩

private theorem Valid.dropAtLimit {parents : Nat → List Nat} {s : State}
    (ok : Valid parents s) (frame : Frame) (rest : List Frame) (parent : Nat)
    (siblings : List Nat) (hs : s.stack = frame :: rest) (hp : frame.pending = parent :: siblings)
    (kind : IssueKind) (limitKind : kind = .depth ∨ kind = .count) :
    Valid parents ({s with stack := { frame with pending := siblings } :: rest}.report kind parent) := by
  have limited : (s.report kind parent).limited := by
    rcases limitKind with rfl | rfl
    · by_cases h : s.depthReported = true <;> simp [State.report, State.hasReported, State.limited, h]
    · by_cases h : s.countReported = true <;> simp [State.report, State.hasReported, State.limited, h]
  have next := (ok.report kind parent).dropEdge frame rest parent siblings
    (by simpa using hs) hp (Or.inr (Or.inr limited))
  rcases limitKind with rfl | rfl
  · by_cases h : s.depthReported = true <;> simpa [State.report, State.hasReported, h] using next
  · by_cases h : s.countReported = true <;> simpa [State.report, State.hasReported, h] using next

private theorem walk_valid (parents : Nat → List Nat) (maxDepth : Nat) (s : State)
    (ok : Valid parents s) : Valid parents (walk (m := Id) parents (fun _ _ => ()) maxDepth s) := by
  induction s using walk.induct (maxDepth := maxDepth) with
  | case1 s hs hr =>
    rw [walk]
    split <;> rename_i hStack <;> cases hs.symm.trans hStack
    split <;> rename_i hPending <;> cases hr.symm.trans hPending
    exact ok
  | case2 s hs node rest hr next seen ih =>
    rw [walk]
    split <;> rename_i hStack <;> cases hs.symm.trans hStack
    split <;> rename_i hPending <;> cases hr.symm.trans hPending
    simp only [Bind.bind, seen, ite_true]
    exact ih (ok.withRoots rest)
  | case3 s hs node rest hr seen exhausted =>
    rw [walk]
    split <;> rename_i hStack <;> cases hs.symm.trans hStack
    split <;> rename_i hPending <;> cases hr.symm.trans hPending
    simp only [Bind.bind, seen, exhausted, ↓reduceDIte]
    exact ok.report .count node
  | case4 s hs node rest hr next seen budget ih =>
    rw [walk]
    split <;> rename_i hStack <;> cases hs.symm.trans hStack
    split <;> rename_i hPending <;> cases hr.symm.trans hPending
    simp only [Bind.bind, seen, budget, ↓reduceDIte]
    have rootsValid : Valid parents next := ok.withRoots rest
    have fresh : ¬next.active.contains node = true := by
      simp [next, ok.active, hs]
    exact ih (parents node) (rootsValid.push node fresh seen (by simp [next, hs]))
  | case5 s frame rest hs hp ih =>
    rw [walk]
    split <;> rename_i hStack <;> cases hs.symm.trans hStack
    split <;> rename_i hPending <;> cases hp.symm.trans hPending
    exact ih (ok.finish frame rest hs hp)
  | case6 s frame rest hs parent siblings hp next active ih =>
    rw [walk]
    split <;> rename_i hStack <;> cases hs.symm.trans hStack
    split <;> rename_i hPending <;> cases hp.symm.trans hPending
    simp only [Bind.bind, active, ite_true]
    have active := (ok.active parent).mp active
    simp only [hs, List.map_cons, List.mem_cons] at active
    have path : Reaches parents parent frame.node := by
      rcases active with rfl | active
      · exact .refl _
      · obtain ⟨ancestor, ha, rfl⟩ := List.mem_map.mp active
        exact (List.pairwise_cons.mp (hs ▸ ok.chain)).1 ancestor ha
    exact ih ((ok.dropEdge frame rest parent siblings hs hp (Or.inr (Or.inl path))).report .cycle parent)
  | case7 s frame rest hs parent siblings hp next active seen ih =>
    rw [walk]
    split <;> rename_i hStack <;> cases hs.symm.trans hStack
    split <;> rename_i hPending <;> cases hp.symm.trans hPending
    simp only [Bind.bind, active, seen, ite_true]
    exact ih (ok.dropEdge frame rest parent siblings hs hp (Or.inl ((ok.finished parent).mp seen)))
  | case8 s frame rest hs parent siblings hp next active seen deep ih =>
    rw [walk]
    split <;> rename_i hStack <;> cases hs.symm.trans hStack
    split <;> rename_i hPending <;> cases hp.symm.trans hPending
    simp only [Bind.bind, active, seen, deep, ite_true]
    exact ih (ok.dropAtLimit frame rest parent siblings hs hp .depth (Or.inl rfl))
  | case9 s frame rest hs parent siblings hp next active seen deep exhausted ih =>
    rw [walk]
    split <;> rename_i hStack <;> cases hs.symm.trans hStack
    split <;> rename_i hPending <;> cases hp.symm.trans hPending
    simp only [Bind.bind, active, seen, deep, exhausted, Bool.false_eq_true, ite_false, ↓reduceDIte]
    simpa only [next, exhausted] using
      ih (ok.dropAtLimit frame rest parent siblings hs hp .count (Or.inr rfl))
  | case10 s frame rest hs parent siblings hp active seen deep budget ih =>
    rw [walk]
    split <;> rename_i hStack <;> cases hs.symm.trans hStack
    split <;> rename_i hPending <;> cases hp.symm.trans hPending
    simp only [Bind.bind, active, seen, deep, budget, ite_false, ↓reduceDIte]
    apply ih (parents parent)
    apply ok.push parent active seen
    have edge := ok.pendingEdges frame (hs ▸ List.mem_cons_self ..) parent (hp ▸ List.mem_cons_self ..)
    intro older hOlder
    rw [hs, List.mem_cons] at hOlder
    rcases hOlder with rfl | hOlder
    · exact Reaches.extend (.refl _) edge
    · exact Reaches.extend ((List.pairwise_cons.mp (hs ▸ ok.chain)).1 older hOlder) edge

private theorem initial_valid (parents : Nat → List Nat) (roots : List Nat) (maxTypes : Nat) :
    Valid parents { roots := roots, remaining := maxTypes } := by
  constructor <;> simp [Ordered]

/-- A completed nominal appears once, even with repeated roots, shared parents, or cycles. -/
theorem no_duplicate_visits (parents : Nat → List Nat) (roots : List Nat) (maxDepth maxTypes : Nat) :
    (plan parents roots maxDepth maxTypes).order.Nodup := by
  let s : State := walk (m := Id) parents (fun _ _ => ()) maxDepth { roots := roots, remaining := maxTypes }
  have valid : Valid parents s := walk_valid parents maxDepth _ (initial_valid parents roots maxTypes)
  have h : s.order.Nodup := valid.distinct.sublist (List.sublist_append_right _ _)
  change s.order.reverse.Nodup
  rw [List.Nodup, List.pairwise_reverse]
  exact h.imp (fun hne => Ne.symm hne)

private theorem Ordered.earlier {parents : Nat → List Nat} {limited : Prop}
    (later earlier : List Nat) (node parent : Nat) (edge : parent ∈ parents node)
    (ok : Ordered parents limited (later ++ node :: earlier)) :
    Resolved parents limited earlier node parent := by
  induction later with
  | nil => exact ok.2 parent edge
  | cons _ _ ih => exact ih ok.1

/-- Without a depth or count rejection, a declared parent precedes its child
    whenever their edge is outside a directed cycle, even in a cyclic graph. -/
theorem parent_first (parents : Nat → List Nat) (roots : List Nat) (maxDepth maxTypes : Nat)
    (earlier later : List Nat) (node parent : Nat)
    (order : (plan parents roots maxDepth maxTypes).order = earlier ++ node :: later)
    (withinLimits : (plan parents roots maxDepth maxTypes).limitReached = false)
    (edge : parent ∈ parents node) (outsideCycle : ¬Reaches parents parent node) :
    parent ∈ earlier := by
  let s : State := walk (m := Id) parents (fun _ _ => ()) maxDepth { roots := roots, remaining := maxTypes }
  have valid : Valid parents s := walk_valid parents maxDepth _ (initial_valid parents roots maxTypes)
  change s.order.reverse = _ at order
  change (s.depthReported || s.countReported) = false at withinLimits
  have reverseOrder : s.order = later.reverse ++ node :: earlier.reverse := by
    simpa [List.reverse_append, List.reverse_cons, List.append_assoc] using congrArg List.reverse order
  have ordered := valid.ordered
  rw [reverseOrder] at ordered
  rcases ordered.earlier later.reverse earlier.reverse node parent edge with found | inCycle | limited
  · simpa using found
  · exact False.elim (outsideCycle inCycle)
  · simp [State.limited] at limited
    simp [Bool.or_eq_false_iff] at withinLimits
    simp_all

end ParserProofs.NominalLayoutOrder
