import Init.Data.Array.Find
import Init.Data.List.Nat.Range
import Init.Data.List.Sort.Lemmas
import Std.Data.HashMap.Lemmas
import Std.Data.HashSet.Lemmas

section

namespace ParserProofs.InlineCopyTargetTypeUpdate

structure Input where
  isUnitPlaceholder : Bool
  sourceIsUnit : Bool
  sourceMatchesInlineReturn : Bool
  targetHasExpression : Bool
  targetHasType : Bool
  targetTypeMatchesSource : Bool
  deriving DecidableEq, Repr

inductive Decision where
  | keep
  | setTargetType
  | rebindTarget
  deriving DecidableEq, Repr

def shouldRetype (input : Input) : Bool :=
  if input.isUnitPlaceholder then
    !input.sourceIsUnit
  else
    input.sourceMatchesInlineReturn && !input.targetTypeMatchesSource

def decide (input : Input) : Decision :=
  if shouldRetype input then
    if input.targetHasType || !input.targetHasExpression then .rebindTarget else .setTargetType
  else
    .keep

theorem unit_placeholder_retypes_iff_non_unit (input : Input)
    (placeholder : input.isUnitPlaceholder = true) :
    shouldRetype input = !input.sourceIsUnit := by
  simp [shouldRetype, placeholder]

theorem ordinary_copy_retypes_iff_return_match_and_type_difference (input : Input)
    (notPlaceholder : input.isUnitPlaceholder = false) :
    shouldRetype input = (input.sourceMatchesInlineReturn && !input.targetTypeMatchesSource) := by
  simp [shouldRetype, notPlaceholder]

theorem retyping_known_target_rebinds (input : Input)
    (retype : shouldRetype input = true) (known : input.targetHasType = true) :
    decide input = .rebindTarget := by
  simp [decide, retype, known]

theorem retyping_missing_expression_rebinds (input : Input)
    (retype : shouldRetype input = true) (missing : input.targetHasExpression = false) :
    decide input = .rebindTarget := by
  simp [decide, retype, missing]

theorem retyping_untyped_target_sets_type (input : Input)
    (retype : shouldRetype input = true) (hasExpression : input.targetHasExpression = true)
    (untyped : input.targetHasType = false) :
    decide input = .setTargetType := by
  simp [decide, retype, hasExpression, untyped]

end ParserProofs.InlineCopyTargetTypeUpdate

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

end ParserProofs.InlineExprAliasResolution

namespace ParserProofs.InlineLabelRelocation

structure Plan where
  entries : List (Nat × Nat)
  nextLabel : Nat

/-- The caller has already reserved every label below `first`. The source
labels are distinct KIR label IDs, encoded in signed order by the bridge. -/
def plan (sources : List Nat) (first limit : Nat) : Option Plan :=
  let nextLabel := first + sources.length
  if nextLabel ≤ limit then
    some ⟨(sources.mergeSort (· ≤ ·)).zipIdx first, nextLabel⟩
  else none

def Plan.rewriteTarget (p : Plan) (source : Nat) : Nat :=
  (p.entries.lookup source).getD source

private theorem lookup_mem {entries : List (Nat × Nat)}
    (h : List.lookup source entries = some target) :
    (source, target) ∈ entries := by
  obtain ⟨before, after, rfl, _⟩ := List.lookup_eq_some_iff.mp h
  simp

theorem allocation_injective (h : plan sources first limit = some p)
    (ha : p.entries.lookup a = some target) (hb : p.entries.lookup b = some target) :
    a = b := by
  simp only [plan] at h
  split at h
  · cases h
    have ha' := lookup_mem ha
    have hb' := lookup_mem hb
    rw [List.mem_zipIdx_iff_le_and_getElem?_sub] at ha' hb'
    exact Option.some.inj (ha'.2.symm.trans hb'.2)
  · contradiction

theorem allocated_target_in_range (h : plan sources first limit = some p)
    (ha : p.entries.lookup source = some target) :
    first ≤ target ∧ target < p.nextLabel ∧ p.nextLabel ≤ limit := by
  simp only [plan] at h
  split at h
  · rename_i fits
    cases h
    have entry := lookup_mem ha
    refine ⟨List.le_snd_of_mem_zipIdx entry, ?_, fits⟩
    simpa using List.snd_lt_add_of_mem_zipIdx entry
  · contradiction

theorem plan_covers_source (h : plan sources first limit = some p) (hs : source ∈ sources) :
    ∃ target, p.entries.lookup source = some target := by
  simp only [plan] at h
  split at h
  · cases h
    have present : source ∈ (List.zipIdx (sources.mergeSort (· ≤ ·)) first).map Prod.fst := by
      simpa [List.zipIdx_map_fst] using hs
    obtain ⟨entry, he, rfl⟩ := List.mem_map.mp present
    cases e : ((sources.mergeSort (· ≤ ·)).zipIdx first).lookup entry.1 with
    | none => simpa using List.lookup_eq_none_iff.mp e entry he
    | some target => exact ⟨target, rfl⟩
  · contradiction

/-- Applying the plan to a reference stream rewrites every occurrence of a
source label to its allocated target, including repeated references. -/
theorem all_references_relocate (h : plan sources first limit = some p) (hs : source ∈ sources) :
    ∃ target, p.entries.lookup source = some target ∧
      ∀ (references : List Nat) (i : Nat), references[i]? = some source →
        (references.map p.rewriteTarget)[i]? = some target := by
  obtain ⟨target, ht⟩ := plan_covers_source h hs
  exact ⟨target, ht, fun references i hi => by simp [List.getElem?_map, hi, Plan.rewriteTarget, ht]⟩

end ParserProofs.InlineLabelRelocation

namespace ParserProofs.InlineLambdaReturnSelection

def select (symbols : Array UInt64) (invoked : Option UInt64) : Option Nat :=
  match invoked with
  | some symbol => symbols.findIdx? (· == symbol)
  | none => if symbols.size == 1 then some 0 else none

theorem explicit_selects_first_match {symbols : Array UInt64} {symbol : UInt64} {index : Nat} :
    select symbols (some symbol) = some index ↔
      ∃ h : index < symbols.size,
        symbols[index] = symbol ∧
          ∀ earlier (hlt : earlier < index), symbols[earlier]'(Nat.lt_trans hlt h) ≠ symbol := by
  simpa [select] using
    (Array.findIdx?_eq_some_iff_getElem (xs := symbols) (p := (· == symbol)) (i := index))

theorem explicit_miss_has_no_fallback {symbols : Array UInt64} {symbol : UInt64} :
    select symbols (some symbol) = none ↔ ∀ candidate ∈ symbols, candidate ≠ symbol := by
  simp [select]

theorem missing_symbol_selects_only_singleton {symbols : Array UInt64} {index : Nat} :
    select symbols none = some index ↔ symbols.size = 1 ∧ index = 0 := by
  by_cases h : symbols.size = 1
  · simp [select, h, eq_comm]
  · simp [select, h]

end ParserProofs.InlineLambdaReturnSelection

namespace ParserProofs.InlineParameterRebinding

inductive Event where
  | label
  | copy (destination source : UInt64)
  | symbolRef (destination symbol : UInt64)
  | write (destination : UInt64)

abbrev ExprMap := Std.HashMap UInt64 UInt64

structure ScanState where
  provenance : ExprMap := {}
  rebound : Std.HashSet UInt64 := {}

def storageSymbols (events : Array Event) : ExprMap :=
  events.foldl (fun storage event =>
    match event with
    | .symbolRef destination symbol => storage.insert destination symbol
    | _ => storage) {}

def copySource (provenance : ExprMap) (current : UInt64) : Nat → UInt64
  | 0 => current
  | fuel + 1 =>
    match provenance[current]? with
    | some source => if source == current then current else copySource provenance source fuel
    | none => current

private def recordWrite (storage : ExprMap) (state : ScanState) (destination : UInt64) :
    ScanState :=
  match storage[destination]? with
  | some symbol => { state with rebound := state.rebound.insert symbol }
  | none => state

private def overwrite (storage : ExprMap) (state : ScanState) (destination : UInt64) :
    ScanState :=
  recordWrite storage { state with provenance := state.provenance.erase destination } destination

def step (storage : ExprMap) (state : ScanState) : Event → ScanState
  | .label => { state with provenance := {} }
  | .copy destination source =>
    let origin := copySource state.provenance source 16
    let updated := { state with provenance := state.provenance.insert destination origin }
    if origin == destination then updated else recordWrite storage updated destination
  | .symbolRef destination symbol =>
    if storage[destination]? == some symbol then state else overwrite storage state destination
  | .write destination => overwrite storage state destination

def scan (events : Array Event) : Std.HashSet UInt64 :=
  (events.foldl (step (storageSymbols events)) {}).rebound

theorem label_clears_provenance (storage : ExprMap) (state : ScanState) :
    (step storage state .label).provenance = {} := rfl

theorem label_preserves_rebound (storage : ExprMap) (state : ScanState) :
    (step storage state .label).rebound = state.rebound := rfl

theorem invariant_copy_preserves_rebound (storage : ExprMap) (state : ScanState)
    (destination source : UInt64) (same : copySource state.provenance source 16 = destination) :
    (step storage state (.copy destination source)).rebound = state.rebound := by
  simp [step, same]

end ParserProofs.InlineParameterRebinding

namespace ParserProofs.InlinePrimitiveInvokeResults

abbrev ExprID := UInt64
abbrev TypeID := UInt64

inductive Operation where
  | constant (result : ExprID) (parameterReturn : Option TypeID)
  | copy (result source : ExprID)
  | redefine (result : ExprID)
  | call (result callback thrown : Option ExprID) (parameterReturn : Option TypeID)
  | virtualCall (result thrown : Option ExprID)

inductive Fact where
  | callback (returnType : TypeID)
  | invokeResult (type : TypeID)

abbrev State := Std.HashMap ExprID Fact

def callbackReturn (state : State) (expr : ExprID) : Option TypeID :=
  match state[expr]? with
  | some (.callback type) => some type
  | _ => none

private def eraseIfPresent (state : State) (expr : Option ExprID) : State :=
  expr.elim state state.erase

def step (state : State) (operation : Operation) : State :=
  match operation with
  | .constant result (some type) => state.insert result (.callback type)
  | .constant result none | .redefine result => state.erase result
  | .copy result source =>
    match callbackReturn state source with
    | some type => state.insert result (.callback type)
    | none => state.erase result
  | .call result callback thrown parameterReturn =>
    let state := eraseIfPresent state thrown
    match result with
    | none => state
    | some result =>
      let state := state.erase result
      match (callback.bind (callbackReturn state)).or parameterReturn with
      | some type => state.insert result (.invokeResult type)
      | none => state
  | .virtualCall result thrown => eraseIfPresent (eraseIfPresent state result) thrown

theorem selfCopy_preserves_callback (state : State) (expr : ExprID) (type : TypeID)
    (known : state[expr]? = some (.callback type)) :
    (step state (.copy expr expr))[expr]? = some (.callback type) := by
  simp [step, callbackReturn, known]

theorem selfCopy_clears_invokeResult (state : State) (expr : ExprID) (type : TypeID)
    (known : state[expr]? = some (.invokeResult type)) :
    (step state (.copy expr expr))[expr]? = none := by
  simp [step, callbackReturn, known]

theorem call_withResultAsCallback (state : State) (expr : ExprID) (type : TypeID) :
    (step state (.call (some expr) (some expr) none (some type)))[expr]? =
      some (.invokeResult type) := by
  simp [step, eraseIfPresent, callbackReturn, Option.or]

theorem call_withoutResult_erasesThrown (state : State) (expr : ExprID)
    (callback : Option ExprID) (parameterReturn : Option TypeID) :
    (step state (.call none callback (some expr) parameterReturn))[expr]? = none := by
  simp [step, eraseIfPresent]

theorem virtualCall_erasesAliasedOutputs (state : State) (expr : ExprID) :
    (step state (.virtualCall (some expr) (some expr)))[expr]? = none := by
  simp [step, eraseIfPresent]

end ParserProofs.InlinePrimitiveInvokeResults

-- KUU-4908: routing of unprotected throws spliced into a caller by inlining.
-- Protected throws (instructions already carrying a thrown-result slot) keep
-- their target; unprotected calls outside finally guards and rethrows are
-- redirected to the caller's throw dispatch. A terminal rethrow already
-- leaves every callee-local handler, even inside a lexical guard.

namespace ParserProofs

/-- Abstract instruction shape relevant to throw routing. -/
inductive ThrowInstr where
  | other
  | beginGuard
  | endGuard
  | callUnprotected
  | virtualUnprotected
  | rethrow
  deriving DecidableEq, Repr

/-- Per-instruction routing decision. -/
inductive RouteAction where
  | pass
  | routeCall
  | routeRethrow
  deriving DecidableEq, Repr

/-- The routing decision for one instruction at a given guard depth.
    Unprotected calls inside local guards retain their existing routing.
    A terminal rethrow always escapes the callee and must reach the caller. -/
def routeOne (depth : Int) : ThrowInstr → RouteAction
  | .callUnprotected => if depth == 0 then .routeCall else .pass
  | .virtualUnprotected => if depth == 0 then .routeCall else .pass
  | .rethrow => .routeRethrow
  | _ => .pass

/-- The guard depth after processing one instruction. -/
def depthAfter (depth : Int) : ThrowInstr → Int
  | .beginGuard => depth + (1 : Int)
  | .endGuard => depth - (1 : Int)
  | _ => depth

/-- Scan the instruction list, emitting one routing decision per instruction. -/
def routeScan : List ThrowInstr → Int → List RouteAction
  | [], _ => []
  | i :: rest, depth => routeOne depth i :: routeScan rest (depthAfter depth i)

/-- Ordinary calls belonging to a finally guard retain local control flow. -/
theorem routeOne_guarded_calls_pass (depth : Int) (h : depth > 0) :
    routeOne depth .callUnprotected = .pass ∧ routeOne depth .virtualUnprotected = .pass := by
  have hz : ¬(depth == 0) = true := by
    intro hb
    have : depth = 0 := of_decide_eq_true (by simpa [beq_iff_eq] using hb)
    omega
  simp [routeOne, hz]

/-- An escaping rethrow must route regardless of the surrounding lexical guards. -/
theorem routeOne_rethrow (depth : Int) :
    routeOne depth .rethrow = .routeRethrow := rfl

/-- Unprotected calls at guard depth zero are always routed. -/
theorem routeOne_top_call_routed :
    routeOne 0 .callUnprotected = .routeCall := rfl

theorem routeOne_top_virtual_routed :
    routeOne 0 .virtualUnprotected = .routeCall := rfl

/-- The scan emits exactly one decision per input instruction. -/
theorem routeScan_length (instrs : List ThrowInstr) (depth : Int) :
    (routeScan instrs depth).length = instrs.length := by
  induction instrs generalizing depth with
  | nil => rfl
  | cons i rest ih => simp [routeScan, ih]

end ParserProofs

namespace ParserProofs.InlineUnboxedArgument

inductive Definition where
  | copy (source : UInt32)
  | call (callee : UInt32)

abbrev ReadDefinition := Nat → UInt32 → Option Definition

def latestDefinition (read : ReadDefinition) (value : UInt32) : Nat → Option Definition
  | 0 => none
  | index + 1 =>
    match read index value with
    | some definition => some definition
    | none => latestDefinition read value index

theorem latestDefinition_shadows (read : ReadDefinition) (value : UInt32) (index : Nat)
    (definition : Definition) (atIndex : read index value = some definition) :
    latestDefinition read value (index + 1) = some definition := by
  simp [latestDefinition, atIndex]

private def walk (read : ReadDefinition) (count : Nat) (unboxCallees : List UInt32)
    (value : UInt32) (visited : Std.HashSet UInt32) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    if visited.contains value then false
    else
      match latestDefinition read value count with
      | none => false
      | some (.copy source) => walk read count unboxCallees source (visited.insert value) fuel
      | some (.call callee) => unboxCallees.contains callee

def alreadyUnboxed (read : ReadDefinition) (count : Nat) (unboxCallees : List UInt32)
    (argument : UInt32) : Bool :=
  walk read count unboxCallees argument {} (count + 1)

theorem alreadyUnboxed_of_latest_call (read : ReadDefinition) (count : Nat)
    (unboxCallees : List UInt32) (argument callee : UInt32)
    (definition : latestDefinition read argument count = some (.call callee)) :
    alreadyUnboxed read count unboxCallees argument = unboxCallees.contains callee := by
  simp [alreadyUnboxed, walk, definition]

theorem alreadyUnboxed_of_self_copy (read : ReadDefinition) (count : Nat)
    (unboxCallees : List UInt32) (argument : UInt32)
    (definition : latestDefinition read argument count = some (.copy argument)) :
    alreadyUnboxed read count unboxCallees argument = false := by
  cases count <;> simp [alreadyUnboxed, walk, definition]

end ParserProofs.InlineUnboxedArgument

end

section

namespace ParserProofs.ConsolePrintPrimitive

inductive Primitive where
  | boolean | char | int | long | float | double | ulong | byte | short
  deriving DecidableEq

def runtimePrimitive : String → Option Primitive
  | "kk_box_bool" | "kk_unbox_bool" => some .boolean
  | "kk_box_char" | "kk_unbox_char" | "kk_char_sequence_get" => some .char
  | "kk_box_int" | "kk_unbox_int" => some .int
  | "kk_box_long" | "kk_box_long_nonnull" | "kk_unbox_long" => some .long
  | "kk_box_float" | "kk_unbox_float" => some .float
  | "kk_box_double" | "kk_box_double_nonnull" | "kk_unbox_double" => some .double
  | "kk_box_ulong" | "kk_box_ulong_nonnull" | "kk_unbox_ulong" => some .ulong
  | "kk_box_byte" => some .byte
  | "kk_box_short" => some .short
  | _ => none

inductive Producer where
  | copy (source : Nat)
  | call (callee : String)

private def inferFromTable
    (steps : InlineExprAliasResolution.StepTable) (primitives : Array (Option Primitive))
    (start : Nat) : Option Primitive :=
  let endpoint := InlineExprAliasResolution.resolve steps start
  match InlineExprAliasResolution.successor steps endpoint with
  | some _ => none
  | none => primitives[endpoint]?.join

def infer (nodeCount start : Nat) (producers : Array (Nat × Producer)) : Option Primitive := Id.run do
  let mut steps := Array.replicate nodeCount nodeCount
  let mut primitives := Array.replicate nodeCount none
  for (result, producer) in producers do
    match producer with
    | .copy source =>
      steps := steps.setIfInBounds result source
      primitives := primitives.setIfInBounds result none
    | .call callee =>
      if let some primitive := runtimePrimitive callee then
        steps := steps.setIfInBounds result nodeCount
        primitives := primitives.setIfInBounds result (some primitive)
  return inferFromTable steps primitives start

private theorem inferFromTable_noPrimitiveAtCycle
    (steps : InlineExprAliasResolution.StepTable) (primitives : Array (Option Primitive))
    (start repeated : Nat) (bound : start < steps.size)
    (path : InlineExprAliasResolution.CleanCycle steps (fun _ => False) start repeated)
    (edge : (InlineExprAliasResolution.successor steps repeated).isSome = true) :
    inferFromTable steps primitives start = none := by
  unfold inferFromTable
  rw [InlineExprAliasResolution.resolve_follows_clean_cycle steps start repeated bound path]
  cases h : InlineExprAliasResolution.successor steps repeated with
  | none => simp [h] at edge
  | some _ => simp [h]

end ParserProofs.ConsolePrintPrimitive

end
