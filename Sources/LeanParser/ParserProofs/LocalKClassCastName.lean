import Std

namespace ParserProofs.LocalKClassCastName

structure DeclRange where
  file : Int
  start : Int
  finish : Int

def DeclRange.contains (outer inner : DeclRange) : Bool :=
  outer.file == inner.file && outer.start <= inner.start && inner.finish <= outer.finish

structure Declaration where
  id : Int
  parent : Int
  range : DeclRange
  callable : Bool
  anonymous : Bool

def eligibleOwner (target candidate : Declaration) : Bool :=
  candidate.callable && candidate.id != target.id && candidate.parent != target.id
    && candidate.range.contains target.range

def narrower (lhs rhs : Declaration) : Bool :=
  let lhsWidth := lhs.range.finish - lhs.range.start
  let rhsWidth := rhs.range.finish - rhs.range.start
  lhsWidth < rhsWidth || (lhsWidth == rhsWidth && lhs.id < rhs.id)

def chooseOwner (target : Declaration) (best : Option Declaration) (candidate : Declaration) :
    Option Declaration :=
  if eligibleOwner target candidate then
    match best with
    | none => some candidate
    | some owner => if narrower candidate owner then some candidate else best
  else best

def precedingSibling (target owner candidate : Declaration) : Bool :=
  candidate.anonymous && candidate.id != target.id
    && owner.range.contains candidate.range && candidate.range.file == target.range.file
    && candidate.range.start < target.range.start

def plan (target : Declaration) (declarations : List Declaration) : Option (Int × Nat) := do
  let owner ← declarations.foldl (chooseOwner target) none
  let ordinal := if target.anonymous then declarations.countP (precedingSibling target owner) + 1 else 0
  return (owner.id, ordinal)

def render (ownerComponents : List String) (name : String) (ordinal : Nat) : Option String :=
  let owner := String.intercalate "." ownerComponents
  if owner.isEmpty then none
  else some (owner ++ "$" ++ if ordinal == 0 then name else toString ordinal)

theorem chooseOwner_eligible (target : Declaration) (declarations : List Declaration)
    (best owner : Declaration)
    (initial : ∀ previous, some best = some previous → eligibleOwner target previous = true)
    (selected : declarations.foldl (chooseOwner target) (some best) = some owner) :
    eligibleOwner target owner = true := by
  induction declarations generalizing best with
  | nil => exact initial owner selected
  | cons candidate rest ih =>
    simp only [List.foldl_cons, chooseOwner] at selected
    split at selected
    next eligible =>
      split at selected
      · exact ih candidate (by intro previous h; cases h; exact eligible) selected
      · exact ih best initial selected
    · exact ih best initial selected

theorem sameStart_isNotPreceding (target owner candidate : Declaration)
    (sameStart : candidate.range.start = target.range.start) :
    precedingSibling target owner candidate = false := by
  simp [precedingSibling, sameStart]

end ParserProofs.LocalKClassCastName
