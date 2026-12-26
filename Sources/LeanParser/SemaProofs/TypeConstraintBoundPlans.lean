import Std.Data.HashSet.Lemmas

section

/- Original module: PrimitiveUpperBound. -/

namespace ParserProofs.PrimitiveUpperBound

inductive Mode where
  | arithmetic
  | value
  deriving BEq

inductive Nullability where
  | nonNull
  | nullable
  | platform
  deriving BEq, DecidableEq

structure Primitive where
  identity : UInt64
  nullability : Nullability
  deriving DecidableEq

inductive Node where
  | other
  | nonNullAny
  | primitive (value : Primitive)
  | intersection (parts : Array Nat)
  | capture (nullability : Nullability) (upper : Nat)
  | parameter (nullability : Nullability) (symbol : UInt64) (bounds : Array Nat)
  deriving Inhabited

private inductive Selection where
  | empty
  | unique (value : Primitive)
  | ambiguous

private def Selection.add (selection : Selection) (candidate : Option Primitive) : Selection :=
  match candidate, selection with
  | none, _ => selection
  | some value, .empty => .unique value
  | some value, .unique existing => if value = existing then selection else .ambiguous
  | some _, .ambiguous => .ambiguous

private def Selection.result : Selection → Option Primitive
  | .unique value => some value
  | _ => none

private def accepts (mode : Mode) (nonNull : Bool) (nullability : Nullability) : Bool :=
  mode == .value || nonNull || nullability == .nonNull

private def propagate (nonNull : Bool) (outer : Nullability) (value : Primitive) : Primitive :=
  if nonNull then { value with nullability := .nonNull }
  else if outer == .nullable then { value with nullability := .nullable }
  else value

private abbrev VisitM := ExceptT Unit (StateM (Std.HashSet UInt64))

private def select (children : Array Nat) (visitChild : Nat → VisitM (Option Primitive)) :
    VisitM (Option Primitive) := do
  let mut selection := Selection.empty
  for child in children do
    selection := selection.add (← visitChild child)
  return selection.result

-- A path segment contains only actual, distinct graph nodes. Its length cannot
-- exceed the graph cardinality (the same bound holds for newly visited
-- declared parameter nodes on a recursion path).
private theorem distinctNodesBound (nodes : List Nat) (size : Nat)
    (distinct : nodes.Nodup) (inGraph : ∀ node ∈ nodes, node < size) :
    nodes.length ≤ size := by
  have subset : nodes ⊆ List.range size := fun node h => List.mem_range.mpr (inGraph node h)
  simpa using distinct.length_le_of_subset subset

-- Before visiting another distinct in-graph node, the remaining depth budget
-- is strictly positive. This applies to either of the two path segments below.
private theorem nextNodeHasFuel (node : Nat) (visited : List Nat) (size : Nat)
    (distinct : (node :: visited).Nodup) (inGraph : ∀ i ∈ node :: visited, i < size) :
    size - visited.length > 0 := by
  have bound := distinctNodesBound (node :: visited) size distinct inGraph
  simp only [List.length_cons] at bound
  omega

-- Intersection and capture edges are acyclic in the interned type graph.
-- Between two declared parameters, structural descent therefore visits at most
-- graph.size distinct nodes. Newly visited declared parameters also number at
-- most graph.size, even when their bounds cycle, since their symbol is inserted
-- before recursion. Siblings continue to share that visited-symbol state.
-- These are separate path budgets, not a limit on the total number of visits or
-- an arbitrary depth cap: each new parameter starts a fresh structural segment.
-- Exhaustion denotes malformed input, so fail the whole resolution rather than
-- selecting a candidate from another branch.
private def visit (graph : Array Node) (mode : Mode) (parameterFuel structuralFuel : Nat)
    (node : Nat) (nonNull : Bool) : VisitM (Option Primitive) := do
  match graph.getD node .other with
  | .other | .nonNullAny => return none
  | .primitive value =>
    return if accepts mode nonNull value.nullability then some (propagate nonNull .nonNull value)
      else none
  | .intersection parts =>
    if _remaining : structuralFuel > 0 then
      let childNonNull := nonNull || parts.any fun part =>
        match graph.getD part .other with
        | .nonNullAny => true
        | _ => false
      select parts (fun child => visit graph mode parameterFuel (structuralFuel - 1) child childNonNull)
    else throw ()
  | .capture nullability upper =>
    if !accepts mode nonNull nullability then return none
    if _remaining : structuralFuel > 0 then
      return (← visit graph mode parameterFuel (structuralFuel - 1) upper nonNull).map
        (propagate nonNull nullability)
    else throw ()
  | .parameter nullability symbol bounds =>
    if !accepts mode nonNull nullability || (← get).contains symbol then return none
    if _remaining : parameterFuel > 0 then
      modify (·.insert symbol)
      return (← select bounds (fun child =>
        visit graph mode (parameterFuel - 1) graph.size child nonNull)).map
          (propagate nonNull nullability)
    else throw ()
termination_by (parameterFuel, structuralFuel)
decreasing_by
  · exact Prod.Lex.right _ (Nat.sub_lt _remaining (by decide))
  · exact Prod.Lex.right _ (Nat.sub_lt _remaining (by decide))
  · exact Prod.Lex.left _ _ (Nat.sub_lt _remaining (by decide))

def resolve (graph : Array Node) (mode : Mode) : Option Primitive :=
  match ((visit graph mode graph.size graph.size 0 false).run).run' {} with
  | .ok primitive => primitive
  | .error () => none

theorem repeatedCandidate (value : Primitive) :
    (Selection.unique value |>.add (some value)).result = some value := by
  simp [Selection.add, Selection.result]

theorem definitelyNonNullSuppressesNullability (outer : Nullability) (value : Primitive) :
    (propagate true outer value).nullability = .nonNull := rfl

theorem platformParameterPreservesBoundNullability (value : Primitive) :
    (propagate false .platform value).nullability = value.nullability := rfl

end ParserProofs.PrimitiveUpperBound

end

section

/- Original module: ReceiverConstraintPlans. -/

section

namespace ParserProofs.BuilderReceiverConstraints

def sessionIsOpen (finalized memberExtension : Bool) (classParameters : UInt64) : Bool :=
  !finalized && (!memberExtension || classParameters > 0)

def isCaptured (parameter : UInt64) : Bool :=
  parameter >= 0x100000000

def referencesSession (sessionSymbols receiverSymbols : Array UInt64) : Bool :=
  receiverSymbols.any (fun parameter => !isCaptured parameter && sessionSymbols.contains parameter)

structure ConstraintFacts where
  variables : Array UInt64
  parameters : Array UInt64
  deriving Inhabited

def isAllowed (sessionSymbols : Array UInt64) (constraint : ConstraintFacts) : Bool :=
  constraint.parameters.all (fun parameter => isCaptured parameter || sessionSymbols.contains parameter)

def referencesVariable (sessionVariables : Array UInt64) (constraint : ConstraintFacts) : Bool :=
  constraint.variables.any sessionVariables.contains

def allowedRows (sessionSymbols : Array UInt64) (constraints : List ConstraintFacts) :
    List (ConstraintFacts × Nat) :=
  constraints.zipIdx.filter (fun row => isAllowed sessionSymbols row.1)

def select (sessionSymbols sessionVariables : Array UInt64) (constraints : List ConstraintFacts) :
    List Nat :=
  let allowed := allowedRows sessionSymbols constraints
  if allowed.any (fun row => referencesVariable sessionVariables row.1)
  then allowed.map Prod.snd
  else []

private def selectFast (sessionSymbols sessionVariables : Array UInt64)
    (constraints : List ConstraintFacts) : List Nat :=
  let symbolSet := Std.HashSet.ofList sessionSymbols.toList
  let variableSet := Std.HashSet.ofList sessionVariables.toList
  let allowed := constraints.zipIdx.filter fun row =>
    row.1.parameters.all fun parameter => isCaptured parameter || symbolSet.contains parameter
  if allowed.any fun row => row.1.variables.any variableSet.contains
  then allowed.map Prod.snd
  else []

@[csimp] private theorem select_eq_fast : @select = @selectFast := by
  funext sessionSymbols sessionVariables constraints
  simp only [select, selectFast, allowedRows, isAllowed, referencesVariable]
  have hallowed :
      constraints.zipIdx.filter (fun row =>
        row.1.parameters.all (fun parameter =>
          isCaptured parameter || (Std.HashSet.ofList sessionSymbols.toList).contains parameter)) =
      constraints.zipIdx.filter (fun row =>
        row.1.parameters.all (fun parameter =>
          isCaptured parameter || sessionSymbols.contains parameter)) := by
    apply List.filter_congr
    intro row _
    have hp :
        (fun parameter =>
          isCaptured parameter || (Std.HashSet.ofList sessionSymbols.toList).contains parameter) =
        (fun parameter =>
          isCaptured parameter || sessionSymbols.contains parameter) := by
      funext parameter
      simp
    rw [hp]
  rw [hallowed]
  have hvar :
      (fun row : ConstraintFacts × Nat =>
        row.1.variables.any (Std.HashSet.ofList sessionVariables.toList).contains) =
      (fun row : ConstraintFacts × Nat =>
        row.1.variables.any sessionVariables.contains) := by
    funext row
    have hv :
        (Std.HashSet.ofList sessionVariables.toList).contains = sessionVariables.contains := by
      funext v
      simp
    rw [hv]
  rw [hvar]
  rfl

theorem finalized_session_rejects (memberExtension : Bool) (classParameters : UInt64) :
    sessionIsOpen true memberExtension classParameters = false := by
  simp [sessionIsOpen]

theorem member_extension_requires_class_parameters (finalized : Bool) :
    sessionIsOpen finalized true 0 = false := by
  cases finalized <;> decide

theorem allowed_rows_preserve_order (sessionSymbols : Array UInt64)
    (constraints : List ConstraintFacts) :
    (allowedRows sessionSymbols constraints).Sublist constraints.zipIdx :=
  List.filter_sublist

theorem allowed_row_has_no_foreign_parameter (sessionSymbols : Array UInt64)
    (constraints : List ConstraintFacts) {row : ConstraintFacts × Nat}
    (h : row ∈ allowedRows sessionSymbols constraints) :
    isAllowed sessionSymbols row.1 = true :=
  (List.mem_filter.mp h).2

theorem no_session_evidence_rejects_batch (sessionSymbols sessionVariables : Array UInt64)
    (constraints : List ConstraintFacts)
    (h : (allowedRows sessionSymbols constraints).any
      (fun row => referencesVariable sessionVariables row.1) = false) :
    select sessionSymbols sessionVariables constraints = [] := by
  simp [select, h]

theorem session_evidence_selects_all_allowed_rows (sessionSymbols sessionVariables : Array UInt64)
    (constraints : List ConstraintFacts)
    (h : (allowedRows sessionSymbols constraints).any
      (fun row => referencesVariable sessionVariables row.1) = true) :
    select sessionSymbols sessionVariables constraints =
      (allowedRows sessionSymbols constraints).map Prod.snd := by
  simp [select, h]

end ParserProofs.BuilderReceiverConstraints

end

section

namespace ParserProofs.ReceiverConstraintFeasibility

def mergeBounds (signatureBounds symbolBounds : List UInt64) : List UInt64 :=
  signatureBounds ++ symbolBounds.filter (fun bound => !signatureBounds.contains bound)

private def mergeBoundsFast (signatureBounds symbolBounds : List UInt64) : List UInt64 :=
  let seen := Std.HashSet.ofList signatureBounds
  signatureBounds ++ symbolBounds.filter (fun bound => !seen.contains bound)

@[csimp] private theorem mergeBounds_eq_fast : @mergeBounds = @mergeBoundsFast := by
  funext signatureBounds symbolBounds
  simp only [mergeBounds, mergeBoundsFast]
  have hfilter :
      symbolBounds.filter (fun bound => !(Std.HashSet.ofList signatureBounds).contains bound) =
        symbolBounds.filter (fun bound => !signatureBounds.contains bound) := by
    apply List.filter_congr
    intro bound _
    simp
  rw [hfilter]

/-- Array transport for the same proved prefix/filter bound merge. -/
def mergeBoundsArray (signatureBounds symbolBounds : Array UInt64) : Array UInt64 :=
  (mergeBounds signatureBounds.toList symbolBounds.toList).toArray

private def mergeBoundsArrayFast (signatureBounds symbolBounds : Array UInt64) : Array UInt64 :=
  if signatureBounds.isEmpty then symbolBounds
  else if symbolBounds.isEmpty then signatureBounds
  else
    let seen := Std.HashSet.ofArray signatureBounds
    let capacity := signatureBounds.size + symbolBounds.size
    let signatureCopy := signatureBounds.foldl (fun merged bound => merged.push bound) (Array.mkEmpty capacity)
    symbolBounds.foldl (fun merged bound =>
      if seen.contains bound then merged else merged.push bound) signatureCopy

private theorem mergeArrayFold_eq (seen : Std.HashSet UInt64) (bounds : List UInt64)
    (merged : Array UInt64) :
    (bounds.foldl (fun acc bound => if seen.contains bound then acc else acc.push bound) merged).toList =
      merged.toList ++ bounds.filter (fun bound => !seen.contains bound) := by
  induction bounds generalizing merged with
  | nil => simp
  | cons bound rest ih =>
    cases h : seen.contains bound with
    | false =>
      simp only [List.foldl_cons, h, Bool.false_eq_true, ite_false, ih,
        Array.toList_push, List.filter_cons, Bool.not_false, ite_true, List.append_assoc,
        List.singleton_append]
    | true =>
      simp only [List.foldl_cons, h, ite_true, ih, List.filter_cons, Bool.not_true,
        Bool.false_eq_true, ite_false]

@[csimp] private theorem mergeBoundsArray_eq_fast :
    @mergeBoundsArray = @mergeBoundsArrayFast := by
  funext signatureBounds symbolBounds
  by_cases hs : signatureBounds.isEmpty = true
  · have hs' : signatureBounds = #[] := Array.isEmpty_iff.mp hs
    subst signatureBounds
    apply Array.toList_inj.mp
    simp [mergeBoundsArray, mergeBoundsArrayFast, mergeBounds, List.filter_eq_self]
  by_cases ht : symbolBounds.isEmpty = true
  · have ht' : symbolBounds = #[] := Array.isEmpty_iff.mp ht
    subst symbolBounds
    simp [mergeBoundsArray, mergeBoundsArrayFast, mergeBounds, hs]
  apply Array.toList_inj.mp
  simp only [mergeBoundsArray, mergeBoundsArrayFast, hs, ht, Bool.false_eq_true, ite_false, Array.mkEmpty_eq,
    List.toList_toArray, mergeBounds, ← Array.foldl_toList, List.foldl_push_eq_append',
    Array.empty_append, Array.toArray_toList, mergeArrayFold_eq, Std.HashSet.ofArray_eq_ofList]
  congr 1
  apply List.filter_congr
  intro bound _
  simp

theorem signatureBoundsArePrefix (signatureBounds symbolBounds : List UInt64) :
    (mergeBounds signatureBounds symbolBounds).take signatureBounds.length = signatureBounds := by
  simp [mergeBounds]

theorem onlyNewSymbolBoundsAreAppended (signatureBounds symbolBounds : List UInt64) :
    bound ∈ (mergeBounds signatureBounds symbolBounds).drop signatureBounds.length ↔
      bound ∈ symbolBounds ∧ bound ∉ signatureBounds := by
  simp [mergeBounds, List.mem_filter]

inductive Comparison where
  | accept
  | nominal
  | structural

def comparison (unresolvedBound : Bool) (actualHead targetHead : Option UInt32) : Comparison :=
  if unresolvedBound then .accept
  else match actualHead, targetHead with
    | some actual, some target => if actual == target then .accept else .nominal
    | _, _ => .structural

theorem unresolvedBoundIsFeasible (actualHead targetHead : Option UInt32) :
    comparison true actualHead targetHead = .accept := rfl

theorem distinctNominalHeadsUseNominalComparison (actual target : UInt32) (h : actual ≠ target) :
    comparison false (some actual) (some target) = .nominal := by
  simp [comparison, h]

theorem missingActualHeadUsesStructuralComparison (targetHead : Option UInt32) :
    comparison false none targetHead = .structural := rfl

theorem missingTargetHeadUsesStructuralComparison (actualHead : Option UInt32) :
    comparison false actualHead none = .structural := by
  cases actualHead <;> rfl

end ParserProofs.ReceiverConstraintFeasibility

end

end
