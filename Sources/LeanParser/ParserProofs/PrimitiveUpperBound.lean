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

-- Intersection and capture edges are acyclic in the interned type graph.
-- Declared bounds can cycle and share one visited set across siblings.
private partial def visit (graph : Array Node) (mode : Mode) (node : Nat) (nonNull : Bool) :
    StateM (Std.HashSet UInt64) (Option Primitive) := do
  let select (children : Array Nat) (childNonNull : Bool) := do
    let mut selection := Selection.empty
    for child in children do
      selection := selection.add (← visit graph mode child childNonNull)
    return selection.result
  match graph.getD node .other with
  | .other | .nonNullAny => return none
  | .primitive value =>
    return if accepts mode nonNull value.nullability then some (propagate nonNull .nonNull value)
      else none
  | .intersection parts =>
    let childNonNull := nonNull || parts.any fun part =>
      match graph.getD part .other with
      | .nonNullAny => true
      | _ => false
    select parts childNonNull
  | .capture nullability upper =>
    if !accepts mode nonNull nullability then return none
    return (← visit graph mode upper nonNull).map (propagate nonNull nullability)
  | .parameter nullability symbol bounds =>
    if !accepts mode nonNull nullability || (← get).contains symbol then return none
    modify (·.insert symbol)
    return (← select bounds nonNull).map (propagate nonNull nullability)

def resolve (graph : Array Node) (mode : Mode) : Option Primitive :=
  (visit graph mode 0 false).run' {}

theorem repeatedCandidate (value : Primitive) :
    (Selection.unique value |>.add (some value)).result = some value := by
  simp [Selection.add, Selection.result]

theorem definitelyNonNullSuppressesNullability (outer : Nullability) (value : Primitive) :
    (propagate true outer value).nullability = .nonNull := rfl

theorem platformParameterPreservesBoundNullability (value : Primitive) :
    (propagate false .platform value).nullability = value.nullability := rfl

end ParserProofs.PrimitiveUpperBound
