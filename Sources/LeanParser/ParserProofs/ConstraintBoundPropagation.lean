import Init.Data.Array.Lemmas
import Init.Data.List.Find

set_option warningAsError true

namespace ParserProofs.ConstraintBoundPropagation

abbrev TypeKey := UInt32
abbrev IsSubtype := TypeKey → TypeKey → Bool

inductive Origin where
  | declared
  | literal (id : Nat)
  deriving DecidableEq

structure LowerBounds where
  types : List TypeKey := []
  marks : List (TypeKey × Origin) := []

structure Bounds where
  lower : Array LowerBounds
  upper : Array (List TypeKey)

structure Edge where
  left : Nat
  right : Nat

def appendUnique (bounds : List TypeKey) (type : TypeKey) : List TypeKey × Bool :=
  if bounds.contains type then (bounds, false) else (bounds ++ [type], true)

def insertLower (isSubtype : IsSubtype) (bounds : List TypeKey)
    (type : TypeKey) : List TypeKey × Bool :=
  if bounds.any (isSubtype type) then
    (bounds, false)
  else
    let retained := bounds.filter fun old => !isSubtype old type
    let types := (appendUnique retained type).1
    (types, types != bounds)

def mergeMark (marks : List (TypeKey × Origin)) (type : TypeKey) (origin : Origin) :
    List (TypeKey × Origin) :=
  if marks.lookup type = some .declared then marks
  else (type, origin) :: marks.filter (fun entry => entry.1 != type)

def transferLowerBound (isSubtype : IsSubtype) (source : LowerBounds)
    (current : LowerBounds × Bool) (type : TypeKey) : LowerBounds × Bool :=
  let (target, changed) := current
  let (types, inserted) := insertLower isSubtype target.types type
  let origin := (source.marks.lookup type).getD .declared
  let newDeclaration := decide (origin = .declared ∧ target.marks.lookup type ≠ some .declared)
  let marks := if inserted || newDeclaration then mergeMark target.marks type origin else target.marks
  ({ types, marks }, changed || inserted || newDeclaration)

def transferLower (isSubtype : IsSubtype) (source target : LowerBounds) : LowerBounds × Bool :=
  source.types.foldl (transferLowerBound isSubtype source) (target, false)

def transferUpper (source target : List TypeKey) : List TypeKey × Bool :=
  source.foldl (fun (bounds, changed) type =>
    let (bounds, inserted) := appendUnique bounds type
    (bounds, changed || inserted)) (target, false)

def transfer (isSubtype : IsSubtype) (bounds : Bounds) (edge : Edge) : Bounds × Bool :=
  let (lower, lowerChanged) :=
    transferLower isSubtype (bounds.lower[edge.left]?.getD {}) (bounds.lower[edge.right]?.getD {})
  let (upper, upperChanged) :=
    transferUpper (bounds.upper[edge.right]?.getD []) (bounds.upper[edge.left]?.getD [])
  ({ lower := bounds.lower.setIfInBounds edge.right lower
     upper := bounds.upper.setIfInBounds edge.left upper }, lowerChanged || upperChanged)

private def sweepEdge (isSubtype : IsSubtype) (current : Bounds × Bool) (edge : Edge) :
    Bounds × Bool :=
  let (next, edgeChanged) := transfer isSubtype current.1 edge
  (next, current.2 || edgeChanged)

def sweep (isSubtype : IsSubtype) (edges : List Edge) (bounds : Bounds) : Bounds × Bool :=
  edges.foldl (sweepEdge isSubtype) (bounds, false)

def run (isSubtype : IsSubtype) (edges : List Edge) (bounds : Bounds) (fuel : Nat) : Bounds :=
  match fuel with
  | 0 => bounds
  | fuel + 1 =>
    let (next, changed) := sweep isSubtype edges bounds
    if changed then run isSubtype edges next fuel else next

def propagate (isSubtype : IsSubtype) (edges : List Edge) (bounds : Bounds)
    (variableCount : Nat) : Bounds :=
  run isSubtype edges bounds (max 1 variableCount)

theorem lowerFlowsLeftToRight (isSubtype : IsSubtype) (bounds : Bounds) (edge : Edge)
    (inBounds : edge.right < bounds.lower.size) :
    (transfer isSubtype bounds edge).1.lower[edge.right]?.getD {} =
      (transferLower isSubtype
        (bounds.lower[edge.left]?.getD {}) (bounds.lower[edge.right]?.getD {})).1 := by
  simp [transfer, inBounds]

theorem upperFlowsRightToLeft (isSubtype : IsSubtype) (bounds : Bounds) (edge : Edge)
    (inBounds : edge.left < bounds.upper.size) :
    (transfer isSubtype bounds edge).1.upper[edge.left]?.getD [] =
      (transferUpper (bounds.upper[edge.right]?.getD []) (bounds.upper[edge.left]?.getD [])).1 := by
  simp [transfer, inBounds]

theorem otherLowerRowsUnchanged (isSubtype : IsSubtype) (bounds : Bounds) (edge : Edge)
    (index : Nat) (other : index ≠ edge.right) :
    (transfer isSubtype bounds edge).1.lower[index]? = bounds.lower[index]? := by
  simp [transfer, Array.getElem?_setIfInBounds, Ne.symm other]

theorem otherUpperRowsUnchanged (isSubtype : IsSubtype) (bounds : Bounds) (edge : Edge)
    (index : Nat) (other : index ≠ edge.left) :
    (transfer isSubtype bounds edge).1.upper[index]? = bounds.upper[index]? := by
  simp [transfer, Array.getElem?_setIfInBounds, Ne.symm other]

theorem mergeMarkPreservesDeclaration (marks : List (TypeKey × Origin))
    (type : TypeKey) (origin : Origin) (declared : marks.lookup type = some .declared) :
    (mergeMark marks type origin).lookup type = some .declared := by
  simp [mergeMark, declared]

theorem mergeMarkInstallsDeclaration (marks : List (TypeKey × Origin)) (type : TypeKey) :
    (mergeMark marks type .declared).lookup type = some .declared := by
  by_cases declared : marks.lookup type = some .declared <;> simp [mergeMark, declared]

theorem mergeMarkPreservesOther (marks : List (TypeKey × Origin)) (type other : TypeKey)
    (origin : Origin) (different : type ≠ other) :
    (mergeMark marks type origin).lookup other = marks.lookup other := by
  have lookupFilter : (marks.filter (fun entry => entry.1 != type)).lookup other =
      marks.lookup other := by
    induction marks with
    | nil => rfl
    | cons entry rest ih =>
      rcases entry with ⟨key, value⟩
      by_cases same : key = type
      · subst key
        simp [List.lookup_cons, beq_eq_false_iff_ne.mpr (Ne.symm different), ih]
      · simp [List.lookup_cons, same, ih]
  unfold mergeMark
  split <;> simp [List.lookup_cons, beq_eq_false_iff_ne.mpr (Ne.symm different), lookupFilter]

theorem transferLowerBoundPreservesDeclaration (isSubtype : IsSubtype) (source : LowerBounds)
    (current : LowerBounds × Bool) (type key : TypeKey)
    (declared : current.1.marks.lookup key = some .declared) :
    (transferLowerBound isSubtype source current type).1.marks.lookup key = some .declared := by
  simp only [transferLowerBound]
  split
  · by_cases same : type = key
    · subst key
      exact mergeMarkPreservesDeclaration _ _ _ declared
    · rw [mergeMarkPreservesOther _ _ _ _ same, declared]
  · exact declared

theorem transferLowerBoundInstallsDeclaration (isSubtype : IsSubtype) (source : LowerBounds)
    (current : LowerBounds × Bool) (type : TypeKey)
    (declared : (source.marks.lookup type).getD .declared = .declared) :
    (transferLowerBound isSubtype source current type).1.marks.lookup type = some .declared := by
  by_cases already : current.1.marks.lookup type = some .declared
  · exact transferLowerBoundPreservesDeclaration isSubtype source current type type already
  · simp [transferLowerBound, declared, already, mergeMarkInstallsDeclaration]

private theorem foldLowerPreservesDeclaration (isSubtype : IsSubtype) (source : LowerBounds)
    (types : List TypeKey) (current : LowerBounds × Bool) (key : TypeKey)
    (declared : current.1.marks.lookup key = some .declared) :
    (types.foldl (transferLowerBound isSubtype source) current).1.marks.lookup key =
      some .declared := by
  induction types generalizing current with
  | nil => exact declared
  | cons type rest ih =>
    exact ih _ (transferLowerBoundPreservesDeclaration isSubtype source current type key declared)

theorem transferLowerPreservesDeclaration (isSubtype : IsSubtype) (source target : LowerBounds)
    (key : TypeKey) (declared : target.marks.lookup key = some .declared) :
    (transferLower isSubtype source target).1.marks.lookup key = some .declared :=
  foldLowerPreservesDeclaration isSubtype source source.types (target, false) key declared

private theorem foldLowerInstallsDeclaration (isSubtype : IsSubtype) (source : LowerBounds)
    (types : List TypeKey) (current : LowerBounds × Bool) (key : TypeKey) (member : key ∈ types)
    (declared : (source.marks.lookup key).getD .declared = .declared) :
    (types.foldl (transferLowerBound isSubtype source) current).1.marks.lookup key =
      some .declared := by
  induction types generalizing current with
  | nil => contradiction
  | cons type rest ih =>
    simp only [List.foldl_cons]
    rcases List.mem_cons.mp member with same | member
    · subst type
      exact foldLowerPreservesDeclaration isSubtype source rest _ key
        (transferLowerBoundInstallsDeclaration isSubtype source current key declared)
    · exact ih _ member

theorem transferLowerInstallsDeclaration (isSubtype : IsSubtype) (source target : LowerBounds)
    (key : TypeKey) (member : key ∈ source.types)
    (declared : (source.marks.lookup key).getD .declared = .declared) :
    (transferLower isSubtype source target).1.marks.lookup key = some .declared :=
  foldLowerInstallsDeclaration isSubtype source source.types (target, false) key member declared

theorem transferPreservesDeclaration (isSubtype : IsSubtype) (bounds : Bounds)
    (edge : Edge) (row : Nat) (key : TypeKey)
    (declared : (bounds.lower[row]?.getD {}).marks.lookup key = some .declared) :
    ((transfer isSubtype bounds edge).1.lower[row]?.getD {}).marks.lookup key =
      some .declared := by
  by_cases target : row = edge.right
  · subst row
    have inBounds : edge.right < bounds.lower.size := by
      by_cases present : edge.right < bounds.lower.size
      · exact present
      · simp [Array.getElem?_eq_none (Nat.le_of_not_lt present)] at declared
    rw [lowerFlowsLeftToRight isSubtype bounds edge inBounds]
    exact transferLowerPreservesDeclaration _ _ _ _ declared
  · rwa [otherLowerRowsUnchanged isSubtype bounds edge row target]

theorem edgeCopiesLowerDeclaration (isSubtype : IsSubtype) (bounds : Bounds) (edge : Edge)
    (key : TypeKey) (inBounds : edge.right < bounds.lower.size)
    (member : key ∈ (bounds.lower[edge.left]?.getD {}).types)
    (declared : (bounds.lower[edge.left]?.getD {}).marks.lookup key = some .declared) :
    ((transfer isSubtype bounds edge).1.lower[edge.right]?.getD {}).marks.lookup key =
      some .declared := by
  rw [lowerFlowsLeftToRight isSubtype bounds edge inBounds]
  exact transferLowerInstallsDeclaration _ _ _ key member (by simp [declared])

theorem sweepPreservesDeclaration (isSubtype : IsSubtype) (edges : List Edge)
    (bounds : Bounds) (row : Nat) (key : TypeKey)
    (declared : (bounds.lower[row]?.getD {}).marks.lookup key = some .declared) :
    ((sweep isSubtype edges bounds).1.lower[row]?.getD {}).marks.lookup key =
      some .declared := by
  unfold sweep
  suffices general : ∀ current : Bounds × Bool,
      (current.1.lower[row]?.getD {}).marks.lookup key = some .declared →
      (((edges.foldl (sweepEdge isSubtype) current).1.lower[row]?).getD {}).marks.lookup key =
        some .declared from general (bounds, false) declared
  induction edges with
  | nil => exact fun _ initial => initial
  | cons edge rest ih =>
    intro current initial
    exact ih _ (transferPreservesDeclaration isSubtype current.1 edge row key initial)

theorem runPreservesDeclaration (isSubtype : IsSubtype) (edges : List Edge)
    (bounds : Bounds) (fuel row : Nat) (key : TypeKey)
    (declared : (bounds.lower[row]?.getD {}).marks.lookup key = some .declared) :
    ((run isSubtype edges bounds fuel).lower[row]?.getD {}).marks.lookup key =
      some .declared := by
  induction fuel generalizing bounds with
  | zero => exact declared
  | succ fuel ih =>
    simp only [run]
    split
    · exact ih _ (sweepPreservesDeclaration isSubtype edges bounds row key declared)
    · exact sweepPreservesDeclaration isSubtype edges bounds row key declared

theorem runStopsAfterUnchangedSweep (isSubtype : IsSubtype) (edges : List Edge)
    (bounds : Bounds) (fuel : Nat) (unchanged : (sweep isSubtype edges bounds).2 = false) :
    run isSubtype edges bounds (fuel + 1) = (sweep isSubtype edges bounds).1 := by
  simp [run, unchanged]

private def repeatSweeps (step : Bounds → Bounds) (bounds : Bounds) (count : Nat) : Bounds :=
  match count with
  | 0 => bounds
  | count + 1 => repeatSweeps step (step bounds) count

theorem runUsesAtMostFuel (isSubtype : IsSubtype) (edges : List Edge) (bounds : Bounds)
    (fuel : Nat) :
    ∃ count ≤ fuel, run isSubtype edges bounds fuel =
      repeatSweeps (fun state => (sweep isSubtype edges state).1) bounds count := by
  induction fuel generalizing bounds with
  | zero => exact ⟨0, Nat.le_refl _, rfl⟩
  | succ fuel ih =>
    simp only [run]
    split
    · obtain ⟨count, bound, eq⟩ := ih (sweep isSubtype edges bounds).1
      exact ⟨count + 1, Nat.succ_le_succ bound, eq⟩
    · exact ⟨1, Nat.succ_le_succ (Nat.zero_le _), rfl⟩

theorem propagationUsesAtMostVariableCount (isSubtype : IsSubtype) (edges : List Edge)
    (bounds : Bounds) (variableCount : Nat) :
    ∃ count ≤ max 1 variableCount, propagate isSubtype edges bounds variableCount =
      repeatSweeps (fun state => (sweep isSubtype edges state).1) bounds count :=
  runUsesAtMostFuel isSubtype edges bounds (max 1 variableCount)

end ParserProofs.ConstraintBoundPropagation
