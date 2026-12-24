import Std.Data.HashSet.Lemmas

set_option warningAsError true

/- Original module: CaptureVariance. -/

-- KUU-4901: variance composition for captured-type upper-bound approximation.
-- Whether an occurrence position admits approximation without introducing
-- assumptions beyond the original upper bound depends on the composed
-- variance: invariant anywhere dominates, and opposing polarities flip.

namespace ParserProofs

inductive CaptureVariance where
  | invariant
  | out
  | input  -- `in` is a keyword; the negative polarity

/-- Variance composition mirroring `capturePosition`: invariant is absorbing,
    equal polarities stay positive, opposing polarities become negative. -/
def composeVariance : CaptureVariance → CaptureVariance → CaptureVariance
  | .invariant, _ => .invariant
  | _, .invariant => .invariant
  | .out, .out => .out
  | .input, .input => .out
  | .out, .input => .input
  | .input, .out => .input

/-- Invariant is absorbing on both sides. -/
theorem composeVariance_invariant_left (inner : CaptureVariance) :
    composeVariance .invariant inner = .invariant := by cases inner <;> rfl

theorem composeVariance_invariant_right (outer : CaptureVariance) :
    composeVariance outer .invariant = .invariant := by cases outer <;> rfl

/-- Double negative polarity composes back to positive. -/
theorem composeVariance_in_in :
    composeVariance .input .input = .out := rfl

/-- Composition is commutative. -/
theorem composeVariance_comm (a b : CaptureVariance) :
    composeVariance a b = composeVariance b a := by
  cases a <;> cases b <;> rfl

/-- Composition is associative, so nested projections compose unambiguously. -/
theorem composeVariance_assoc (a b c : CaptureVariance) :
    composeVariance (composeVariance a b) c = composeVariance a (composeVariance b c) := by
  cases a <;> cases b <;> cases c <;> rfl

/-- Positive positions are a left identity for composition. -/
theorem composeVariance_out_left (inner : CaptureVariance) :
    composeVariance .out inner = inner := by cases inner <;> rfl

/-- The negative polarity is an involution: composing with `in` twice is
    the identity. -/
theorem composeVariance_in_involution (a : CaptureVariance) :
    composeVariance .input (composeVariance .input a) = a := by
  cases a <;> rfl

end ParserProofs

/- Original module: AliasParameterVariance. -/

namespace ParserProofs.AliasParameterVariance

inductive Edge where
  | child (type : UInt32) (variance : CaptureVariance)
  | star

inductive Node where
  | parameter (symbol : UInt32)
  | branches (edges : List Edge)

private def positionBit : CaptureVariance → UInt8
  | .out => 1
  | .input => 2
  | .invariant => 4

def positions [Monad m] (load : UInt32 → m Node) (parameter : UInt32) :
    Nat → CaptureVariance → UInt32 → m UInt8
  | 0, _, _ => pure (positionBit .invariant)
  | fuel + 1, variance, type => do
    match ← load type with
    | .parameter symbol => pure (if symbol == parameter then positionBit variance else 0)
    | .branches edges =>
      edges.foldlM (fun mask edge => do
        match edge with
        | .star => pure mask
        | .child inner direction =>
          let nested ← positions load parameter fuel (composeVariance variance direction) inner
          pure (mask ||| nested)) 0

def declaredVarianceTag : UInt8 → UInt64
  | 0 => 0
  | 1 => 1
  | 2 => 2
  | _ => 3

theorem exhausted_budget (load : UInt32 → Id Node) (parameter root : UInt32)
    (variance : CaptureVariance) :
    positions load parameter 0 variance root = 4 := rfl

theorem star_has_no_occurrence (parameter root : UInt32) (fuel : Nat)
    (variance : CaptureVariance) :
    positions (m := Id) (fun _ => .branches [.star]) parameter (fuel + 1) variance root = 0 := rfl

theorem same_depth_covariant_and_contravariant_are_invariant (parameter : UInt32) :
    declaredVarianceTag (positions (m := Id)
      (fun type => if type == 0 then .branches [.child 1 .out, .child 1 .input]
        else .parameter parameter) parameter 2 .out 0) = 3 := by
  simp [positions, composeVariance, positionBit, declaredVarianceTag, List.foldlM, bind, pure]

end ParserProofs.AliasParameterVariance

/- Original module: CapturedUpperBound. -/

namespace ParserProofs.CapturedUpperBound

structure Frame where
  position : CaptureVariance
  invalidProjection : Bool := false
  containsParameter : Bool := false
  permitsApproximation : Bool := true

def Frame.recordOccurrence (frame : Frame) : Frame :=
  { frame with
    containsParameter := true
    permitsApproximation := frame.permitsApproximation && (match frame.position with
      | .out => true
      | _ => false) }

def Frame.canApproximate (frame : Frame) : Bool :=
  !frame.containsParameter || frame.permitsApproximation

def Frame.includeChild (parent child : Frame) : Frame :=
  { parent with
    containsParameter := parent.containsParameter || child.containsParameter
    permitsApproximation :=
      parent.permitsApproximation && !child.invalidProjection && child.canApproximate }

theorem withoutOccurrence (frame : Frame) (absent : frame.containsParameter = false) :
    frame.canApproximate = true := by
  simp [Frame.canApproximate, absent]

theorem occurrenceRequiresCovariance (position : CaptureVariance) :
    (Frame.recordOccurrence { position }).canApproximate =
      (match position with | .out => true | _ => false) := by
  cases position <;> rfl

theorem invalidProjectionBlocksParentWithOccurrence (parent child : Frame)
    (invalid : child.invalidProjection = true)
    (present : (parent.containsParameter || child.containsParameter) = true) :
    (parent.includeChild child).canApproximate = false := by
  simp [Frame.canApproximate, Frame.includeChild, invalid, present]

end ParserProofs.CapturedUpperBound

/- Original module: UnsafeVarianceSymbols. -/

namespace ParserProofs.UnsafeVarianceSymbols

inductive Reference where
  | branches (children : List UInt32)
  | annotation (base : UInt32) (isUnsafe : Bool)

inductive ResolvedType where
  | branches (children : List UInt32)
  | parameter (symbol : UInt32) (isCaptured : Bool)

def Reference.step [Monad m] (inspect : UInt32 → α → m α) (state : α) :
    Reference → m (List UInt32 × α)
  | .branches children => pure (children, state)
  | .annotation base isUnsafe => do
    let state ← if isUnsafe then inspect base state else pure state
    return ([base], state)

def ResolvedType.localSymbol [Monad m] (isLocal : UInt32 → m Bool) :
    ResolvedType → m (Option UInt32)
  | .parameter symbol false => do
    return if ← isLocal symbol then some symbol else none
  | _ => pure none

-- Both syntax-reference and resolved-type IDs are UInt32. A path contains
-- only distinct IDs from that finite domain; there is no arbitrary depth cap.
private theorem mappedDistinct (ids : List UInt32) (distinct : ids.Nodup) :
    (ids.map UInt32.toNat).Nodup := by
  induction ids with
  | nil => simp
  | cons id rest ih =>
    simp only [List.map_cons, List.nodup_cons] at distinct ⊢
    refine ⟨?_, ih distinct.2⟩
    intro present
    obtain ⟨other, member, equal⟩ := List.mem_map.mp present
    have same : other = id := UInt32.toNat_inj.mp equal
    exact distinct.1 (same ▸ member)

private theorem distinctIDsBound (ids : List UInt32) (distinct : ids.Nodup) :
    ids.length ≤ UInt32.size := by
  have subset : ids.map UInt32.toNat ⊆ List.range UInt32.size := by
    intro n present
    obtain ⟨id, _, equal⟩ := List.mem_map.mp present
    subst n
    exact List.mem_range.mpr (UInt32.toNat_lt_size id)
  simpa using (mappedDistinct ids distinct).length_le_of_subset subset

private abbrev DistinctPath := { ids : List UInt32 // ids.Nodup }

private def emptyPath : DistinctPath := ⟨[], by simp⟩

private def extendPath (path : DistinctPath) (id : UInt32) (fresh : id ∉ path.val) :
    DistinctPath := ⟨id :: path.val, List.nodup_cons.mpr ⟨fresh, path.property⟩⟩

private theorem extendPathDecreases (path : DistinctPath) (id : UInt32)
    (fresh : id ∉ path.val) :
    UInt32.size - (extendPath path id fresh).val.length < UInt32.size - path.val.length := by
  have bound := distinctIDsBound (id :: path.val) (List.nodup_cons.mpr ⟨fresh, path.property⟩)
  simp only [List.length_cons] at bound
  simp only [extendPath, List.length_cons]
  omega

-- The former worklist visited children ++ rest after each step. This is
-- depth-first, left-to-right traversal with the same state and callback order.
-- Only the active path is checked: repeated/shared nodes on different paths
-- must still be loaded and inspected. Malformed cycles fail the full IO
-- computation, so the runtime cannot publish a partial symbol set.
private def visitDepthFirst (step : UInt32 → α → IO (List UInt32 × α))
    (path : DistinctPath) (node : UInt32) (state : α) : IO α := do
  if cycle : node ∈ path.val then
    throw (IO.userError "Cyclic type graph during unsafe variance collection")
  else
    let (children, state) ← step node state
    let next := extendPath path node cycle
    children.foldlM (fun state child => visitDepthFirst step next child state) state
termination_by UInt32.size - path.val.length
decreasing_by exact extendPathDecreases path node cycle

def collectResolved (load : UInt32 → IO ResolvedType) (isLocal : UInt32 → IO Bool)
    (pending : List UInt32) (symbols : Std.HashSet UInt32) : IO (Std.HashSet UInt32) := do
  let step := fun type symbols => do
    match ← load type with
    | .branches children => return (children, symbols)
    | node@(.parameter _ _) =>
      let symbol ← node.localSymbol isLocal
      return ([], symbol.elim symbols symbols.insert)
  pending.foldlM (fun symbols type => visitDepthFirst step emptyPath type symbols) symbols

def collectReferences (load : UInt32 → IO Reference)
    (inspect : UInt32 → Std.HashSet UInt32 → IO (Std.HashSet UInt32))
    (pending : List UInt32) (symbols : Std.HashSet UInt32) : IO (Std.HashSet UInt32) := do
  let step := fun ref symbols => do
    (← load ref).step inspect symbols
  pending.foldlM (fun symbols ref => visitDepthFirst step emptyPath ref symbols) symbols

theorem unrelated_annotation_keeps_its_base (inspect : UInt32 → α → Id α)
    (state : α) (base : UInt32) :
    (Reference.annotation base false).step inspect state = ([base], state) := rfl

theorem unsafe_annotation_inspects_before_continuing (inspect : UInt32 → α → Id α)
    (state : α) (base : UInt32) :
    (Reference.annotation base true).step inspect state = ([base], inspect base state) := rfl

theorem captured_parameter_is_excluded (isLocal : UInt32 → Id Bool) (symbol : UInt32) :
    (ResolvedType.parameter symbol true).localSymbol isLocal = none := rfl

theorem nonlocal_parameter_is_excluded (symbol : UInt32) :
    (ResolvedType.parameter symbol false).localSymbol (m := Id) (fun _ => false) = none := rfl

end ParserProofs.UnsafeVarianceSymbols

/- Original module: ConflictingClassUpperBounds. -/

namespace ParserProofs.ConflictingClassUpperBounds

inductive BoundKind where
  | other
  | primitive
  | stringStruct
  | classType
  | interfaceType

def BoundKind.isClassLike : BoundKind → Bool
  | .primitive | .stringStruct | .classType => true
  | .interfaceType | .other => false

def firstConflict [Monad m] (count : Nat) (kindAt : Nat → m BoundKind)
    (isSubtype : Nat → Nat → m Bool) : m (Option (Nat × Nat)) := do
  if count < 2 then return none

  let mut classLike := #[]
  for index in [:count] do
    if (← kindAt index).isClassLike then
      classLike := classLike.push index

  for i in [:classLike.size] do
    let left := classLike[i]!
    for j in [i + 1:classLike.size] do
      let right := classLike[j]!
      unless ← isSubtype left right do
        unless ← isSubtype right left do
          return some (left, right)

  return none

end ParserProofs.ConflictingClassUpperBounds

/- Original module: MethodTypeParameterBounds. -/

namespace ParserProofs.MethodTypeParameterBounds

def merge (defaultBound : UInt64) (declared stored : List UInt64) : List UInt64 :=
  match declared ++ stored.filter (fun bound => !declared.contains bound) with
  | [] => [defaultBound]
  | bound :: rest => bound :: rest

private def mergeFast (defaultBound : UInt64) (declared stored : List UInt64) : List UInt64 :=
  let seen := Std.HashSet.ofList declared
  match declared ++ stored.filter (fun bound => !seen.contains bound) with
  | [] => [defaultBound]
  | bound :: rest => bound :: rest

@[csimp] private theorem merge_eq_fast : @merge = @mergeFast := by
  funext defaultBound declared stored
  simp only [merge, mergeFast]
  have hfilter :
      stored.filter (fun bound => !(Std.HashSet.ofList declared).contains bound) =
        stored.filter (fun bound => !declared.contains bound) := by
    apply List.filter_congr
    intro bound _
    simp
  rw [hfilter]

theorem merge_no_declared_bounds (defaultBound : UInt64) (stored : List UInt64) :
    merge defaultBound [] stored = if stored.isEmpty then [defaultBound] else stored := by
  cases stored <;> simp [merge]

theorem merge_preserves_declared_prefix_and_stored_order
    (defaultBound first : UInt64) (rest stored : List UInt64) :
    merge defaultBound (first :: rest) stored =
      (first :: rest) ++ stored.filter (fun bound => !(first :: rest).contains bound) := by
  rfl

end ParserProofs.MethodTypeParameterBounds

/- Original module: ProjectionComposition. -/

namespace ParserProofs.ProjectionComposition

inductive Variance where
  | invariant
  | out
  | «in»
  deriving DecidableEq

inductive UseSite where
  | invariant
  | out
  | «in»
  | star
  deriving DecidableEq

inductive Projection where
  | invariant
  | out
  | «in»
  | star
  | invalid
  deriving DecidableEq

def compose (declaration : Variance) : UseSite → Projection
  | .star => .star
  | .invariant =>
    match declaration with
    | .invariant => .invariant
    | .out => .out
    | .«in» => .«in»
  | .out => if declaration = .«in» then .invalid else .out
  | .«in» => if declaration = .out then .invalid else .«in»

theorem star_stays_star (declaration : Variance) :
    compose declaration .star = .star := rfl

theorem invariant_declaration_preserves_use_site (useSite : UseSite) :
    compose .invariant useSite =
      match useSite with
      | .invariant => .invariant
      | .out => .out
      | .«in» => .«in»
      | .star => .star := by
  cases useSite <;> rfl

theorem invariant_use_site_adopts_declaration (declaration : Variance) :
    compose declaration .invariant =
      match declaration with
      | .invariant => .invariant
      | .out => .out
      | .«in» => .«in» := rfl

theorem conflicting_exactly_when_opposite (declaration : Variance) (useSite : UseSite) :
    compose declaration useSite = .invalid ↔
      (declaration = .out ∧ useSite = .«in») ∨
      (declaration = .«in» ∧ useSite = .out) := by
  cases declaration <;> cases useSite <;> decide

-- A matching use-site projection is redundant and keeps its direction (KUU-1381).
theorem matching_directions_stay_the_same :
    compose .out .out = .out ∧ compose .«in» .«in» = .«in» := by
  decide

def composeSubstitution (outer inner : UseSite) : UseSite × Bool :=
  let variance : Option Variance := match outer with
    | .invariant => some .invariant
    | .out => some .out
    | .«in» => some .«in»
    | .star => none
  match variance with
  | none => (.star, false)
  | some variance =>
    match compose variance inner with
    | .invalid => (outer, true)
    | .invariant => (.invariant, false)
    | .out => (.out, false)
    | .«in» => (.«in», false)
    | .star => (.star, false)

theorem substitution_projection (outer inner : UseSite) :
    (composeSubstitution outer inner).1 =
      (if inner = .star then .star else if outer = .invariant then inner else outer) := by
  cases outer <;> cases inner <;> decide

theorem substitution_conflict (outer inner : UseSite) :
    (composeSubstitution outer inner).2 = true ↔
      (outer = .out ∧ inner = .«in») ∨ (outer = .«in» ∧ inner = .out) := by
  cases outer <;> cases inner <;> decide

structure SubstitutionStep where
  projection : UseSite
  nextIndex : Nat

def SubstitutionStep.continues (step : SubstitutionStep) (index : Nat) : Bool :=
  decide (step.projection ≠ .star ∧ step.nextIndex = index + 1)

theorem substitution_back_edge_stops (step : SubstitutionStep) (index : Nat)
    (backEdge : step.nextIndex ≤ index) : step.continues index = false := by
  apply decide_eq_false
  intro h
  omega

def substitutionTerminal (steps : Array SubstitutionStep) : Nat := Id.run do
  for index in [:steps.size] do
    if let some step := steps[index]? then
      if !step.continues index then return index
  return steps.size - 1

structure SubstitutionResolution where
  terminal : Nat
  projection : UseSite
  conflicts : Nat

def resolveSubstitution (steps : Array SubstitutionStep) : SubstitutionResolution := Id.run do
  let terminal := substitutionTerminal steps
  let mut projection := (steps[terminal]?.map (·.projection)).getD .star
  let mut conflicts := 0
  for offset in [:terminal] do
    if let some step := steps[terminal - offset - 1]? then
      let (updated, conflict) := composeSubstitution step.projection projection
      projection := updated
      if conflict then conflicts := conflicts + 1
  return ⟨terminal, projection, conflicts⟩

end ParserProofs.ProjectionComposition

/- Original module: TypeArgumentSubstitution. -/

namespace ParserProofs.TypeArgumentSubstitution

inductive Projection where
  | invariant
  | contravariant
  | covariant
  | star
  deriving DecidableEq

def compose (outer inner : Projection) : Projection :=
  match outer, inner with
  | .star, _ | _, .star => .star
  | .invariant, inner => inner
  | outer, _ => outer

theorem compose_assoc (outer middle inner : Projection) :
    compose (compose outer middle) inner = compose outer (compose middle inner) := by
  cases outer <;> cases middle <;> cases inner <;> rfl

theorem compose_star (outer : Projection) : compose outer .star = .star := by
  cases outer <;> rfl

theorem compose_invariant (outer : Projection) : compose outer .invariant = outer := by
  cases outer <;> rfl

theorem foldl_matches_recursive_unwind (chain : List Projection) (outer : Projection) :
    chain.foldl compose outer = compose outer (chain.foldr compose .invariant) := by
  induction chain generalizing outer with
  | nil => exact (compose_invariant outer).symm
  | cons next rest ih =>
    simp only [List.foldl_cons, List.foldr_cons]
    rw [ih, compose_assoc]

end ParserProofs.TypeArgumentSubstitution

/- Original module: LiftedTypeArgumentSubstitution. -/

namespace ParserProofs.LiftedTypeArgumentSubstitution

inductive Argument where
  | invariant (type : UInt32)
  | out (type : UInt32)
  | «in» (type : UInt32)
  | star

private def assign : (Option UInt32 × Argument) → Option (UInt32 × UInt32)
  | (some typeVar, .invariant type) | (some typeVar, .out type) | (some typeVar, .«in» type) =>
      some (typeVar, type)
  | _ => none

def substitutions (variables : List (Option UInt32)) (arguments : List Argument) :
    List (UInt32 × UInt32) :=
  (variables.zip arguments).filterMap assign

@[simp] theorem no_variables (arguments : List Argument) :
    substitutions [] arguments = [] := by
  cases arguments <;> rfl

@[simp] theorem no_arguments (variables : List (Option UInt32)) :
    substitutions variables [] = [] := by
  cases variables <;> rfl

@[simp] theorem star_skips_its_slot (typeVar : Option UInt32)
    (variables : List (Option UInt32)) (arguments : List Argument) :
    substitutions (typeVar :: variables) (.star :: arguments) =
      substitutions variables arguments := by
  cases typeVar <;> rfl

@[simp] theorem missing_variable_skips_its_slot (argument : Argument)
    (variables : List (Option UInt32)) (arguments : List Argument) :
    substitutions (none :: variables) (argument :: arguments) =
      substitutions variables arguments := by
  rfl

theorem concrete_argument_assigns_its_variable (typeVar type : UInt32)
    (variables : List (Option UInt32)) (arguments : List Argument) :
    let expected := (typeVar, type) :: substitutions variables arguments
    substitutions (some typeVar :: variables) (.invariant type :: arguments) = expected ∧
    substitutions (some typeVar :: variables) (.out type :: arguments) = expected ∧
    substitutions (some typeVar :: variables) (.«in» type :: arguments) = expected := by
  exact ⟨rfl, rfl, rfl⟩

end ParserProofs.LiftedTypeArgumentSubstitution

/- Original module: DestinationHOFBound. -/

set_option warningAsError true

namespace ParserProofs.DestinationHOFBound

/-- Destination-taking collection HOFs handled by the member-call fast path.
    Wire discriminators are defined separately in the runtime decoder. -/
inductive Callee where
  | filterTo | filterNotTo | mapTo | flatMapTo | mapNotNullTo
  | mapIndexedTo | mapIndexedNotNullTo | flatMapIndexedTo
  | filterIndexedTo | mapKeysTo | mapValuesTo
  deriving DecidableEq

/-- The nominal destination upper bound selected for a call. -/
inductive Bound where
  | mutableCollection | mutableMap
  deriving DecidableEq

/-- The projection carried by one destination type argument. `missing` is
    outside Kotlin's type system; it lets the bridge represent a short
    argument list without inventing a type. -/
inductive Projection where
  | invariant | out | «in» | star | missing
  deriving DecidableEq

/-- Swift owns type identity. Lean therefore returns only whether the source
    projection must be consumed, replaced by `Nothing`, or ignored because it
    is outside the selected bound's arity. -/
inductive ArgumentPlan where
  | useProjection | nothing | unused
  deriving DecidableEq

structure Plan where
  bound : Bound
  arity : Nat
  argument0 : ArgumentPlan
  argument1 : ArgumentPlan
  deriving DecidableEq

def requiresMutableMap (callee : Callee) (isMapReceiver : Bool) : Bool :=
  match callee with
  | .mapKeysTo | .mapValuesTo => true
  | .filterTo | .filterNotTo => isMapReceiver
  | _ => false

def boundForCallee (callee : Callee) (isMapReceiver : Bool) : Bound :=
  if requiresMutableMap callee isMapReceiver then .mutableMap else .mutableCollection

def arity : Bound → Nat
  | .mutableCollection => 1
  | .mutableMap => 2

def projectionAt (count position : Nat) (first second : Projection) : Projection :=
  if position < count then
    if position = 0 then first
    else if position = 1 then second
    else .missing
  else .missing

def projectionPlan : Projection → ArgumentPlan
  | .invariant | .out | .«in» => .useProjection
  | .star | .missing => .nothing

/-- This deliberately keeps the production short-circuit: when the class has
    fewer arguments than the bound arity, even an available leading projection
    is replaced by `Nothing`. -/
def argumentPlanAt (boundArity count position : Nat) (first second : Projection) : ArgumentPlan :=
  if position ≥ boundArity then .unused
  else if count < boundArity then .nothing
  else projectionPlan (projectionAt count position first second)

def plan (callee : Callee) (isMapReceiver : Bool) (count : Nat)
    (first second : Projection) : Plan :=
  let bound := boundForCallee callee isMapReceiver
  let boundArity := arity bound
  ⟨bound, boundArity,
    argumentPlanAt boundArity count 0 first second,
    argumentPlanAt boundArity count 1 first second⟩

theorem associative_bound_is_always_mutable_map (isMapReceiver : Bool) :
    requiresMutableMap .mapKeysTo isMapReceiver = true ∧
      requiresMutableMap .mapValuesTo isMapReceiver = true := by
  cases isMapReceiver <;> decide

theorem filter_bound_depends_on_map_receiver (isMapReceiver : Bool) :
    requiresMutableMap .filterTo isMapReceiver = isMapReceiver ∧
      requiresMutableMap .filterNotTo isMapReceiver = isMapReceiver := by
  cases isMapReceiver <;> decide

theorem filter_indexed_bound_is_collection (isMapReceiver : Bool) :
    requiresMutableMap .filterIndexedTo isMapReceiver = false := rfl

theorem bound_arity_matches_required_family (callee : Callee) (isMapReceiver : Bool) :
    arity (boundForCallee callee isMapReceiver) =
      if requiresMutableMap callee isMapReceiver then 2 else 1 := by
  by_cases required : requiresMutableMap callee isMapReceiver <;>
    simp [boundForCallee, arity, required]

theorem valued_projections_use_source_type :
    projectionPlan .invariant = .useProjection ∧
      projectionPlan .out = .useProjection ∧
      projectionPlan .«in» = .useProjection := by
  decide

theorem star_and_missing_projections_are_nothing :
    projectionPlan .star = .nothing ∧ projectionPlan .missing = .nothing := by
  decide

theorem insufficient_arguments_are_nothing
    (boundArity count position : Nat) (first second : Projection)
    (inBounds : position < boundArity) (insufficient : count < boundArity) :
    argumentPlanAt boundArity count position first second = .nothing := by
  unfold argumentPlanAt
  have withinArity : ¬ position ≥ boundArity := Nat.not_le_of_gt inBounds
  simp [withinArity, insufficient]

end ParserProofs.DestinationHOFBound

section

/- Original module: MemberWriteApproximation. -/

namespace ParserProofs.MemberWriteApproximation

inductive Bound where
  | lower
  | upper
  deriving DecidableEq

inductive Projection where
  | invariant
  | out
  | input
  | star

inductive BoundSource where
  | argument
  | declared
  | nothing

def receiverBounds : Projection → BoundSource × BoundSource
  | .invariant => (.argument, .argument)
  | .out => (.nothing, .argument)
  | .input => (.argument, .declared)
  | .star => (.nothing, .declared)

def nestedBound (bound : Bound) (variance : CaptureVariance) : Option Bound :=
  let position := match bound with
    | .lower => CaptureVariance.input
    | .upper => CaptureVariance.out
  match composeVariance position variance with
  | .input => some .lower
  | .out => some .upper
  | .invariant => none

def argumentPlan (bound : Bound) (declaration : CaptureVariance) :
    Projection → Option Bound
  | .invariant => nestedBound bound declaration
  | .out => nestedBound bound .out
  | .input => nestedBound bound .input
  | .star => none

inductive InvariantResult where
  | exact
  | out
  | input
  | nothing
  | nullableAny

def resolveInvariant
    (bound : Bound) (equal lowerIsBottom canProject : Bool) : InvariantResult :=
  if equal then .exact
  else if bound = .lower then .nothing
  else if !canProject then .nullableAny
  else if lowerIsBottom then .out
  else .input

inductive CycleResult where
  | nothing
  | nullableAny

def resolveCycle : Bound → CycleResult
  | .lower => .nothing
  | .upper => .nullableAny

theorem contravariant_argument_flips (bound : Bound) (variance : CaptureVariance) :
    argumentPlan bound variance .input = some (match bound with
      | .lower => .upper
      | .upper => .lower) := by
  cases bound <;> rfl

theorem invariant_argument_needs_both_bounds (bound : Bound) :
    argumentPlan bound .invariant .invariant = none := by
  cases bound <;> rfl

theorem different_invariant_lower_bounds_collapse (bottom projectable : Bool) :
    resolveInvariant .lower false bottom projectable = .nothing := rfl

theorem different_invariant_uppers_project_out_at_bottom :
    resolveInvariant .upper false true true = .out := rfl

theorem different_invariant_uppers_project_in_above_bottom :
    resolveInvariant .upper false false true = .input := rfl

theorem unavailable_projection_yields_nullable_any (bottom : Bool) :
    resolveInvariant .upper false bottom false = .nullableAny := by
  cases bottom <;> rfl

end ParserProofs.MemberWriteApproximation

end
