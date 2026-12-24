import Std.Data.HashSet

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
