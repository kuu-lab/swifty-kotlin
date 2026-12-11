import Init.Data.Array.Lemmas
import Init.Data.List.Find
import Init.Data.List.Lemmas
import ParserProofs.NominalLayoutOrder

set_option warningAsError true

/- Original module: ConstraintRepresentation. -/

-- KUU-4887: a representation of inference constraints with their provenance.
-- Each constraint records its direction (subtype/equality), the locality of
-- its type variable, whether it arose from an explicit type argument or from
-- a value argument, and the diagnostic location — and the encode/decode
-- round trip is proved lossless: nothing about the provenance is dropped
-- when constraints cross the Lean boundary.

namespace ParserProofs

/-- Constraint direction. -/
inductive Direction where
  | subtypeOf
  | equalTo
  deriving DecidableEq

/-- Where the constraint came from. -/
inductive Origin where
  /-- An explicit type argument at the call site. -/
  | explicitTypeArgument
  /-- Inferred from a value argument. -/
  | valueArgument
  /-- An integer literal's expected-type defaulting. -/
  | integerLiteralDefault
  | other
  deriving DecidableEq

/-- A constraint with full provenance. -/
structure ConstraintRepr where
  typeVar : Nat
  typeId : Nat
  direction : Direction
  /-- True when the type variable is local to the current inference scope —
      the locality distinction the solver depends on. -/
  isLocal : Bool
  origin : Origin
  /-- Diagnostic location id — preserved verbatim. -/
  locationId : Nat
  deriving DecidableEq

/-- Dense encoding into a list of words: the wire format crossing the
    boundary. Layout: [typeVar, typeId, direction, isLocal, origin,
    locationId]. -/
def encodeTag : Direction → Nat
  | .subtypeOf => 0
  | .equalTo => 1

def decodeTag : Nat → Direction
  | 0 => .subtypeOf
  | _ => .equalTo

def encodeOrigin : Origin → Nat
  | .explicitTypeArgument => 0
  | .valueArgument => 1
  | .integerLiteralDefault => 2
  | .other => 3

def decodeOrigin : Nat → Origin
  | 0 => .explicitTypeArgument
  | 1 => .valueArgument
  | 2 => .integerLiteralDefault
  | _ => .other

/-- Encode one constraint to six words. -/
def encode (c : ConstraintRepr) : List Nat :=
  [ c.typeVar, c.typeId, encodeTag c.direction,
    if c.isLocal then 1 else 0, encodeOrigin c.origin, c.locationId ]

/-- Decode six words back. -/
def decode : List Nat → Option ConstraintRepr
  | [tv, ty, dir, loc, orig, locId] =>
      some ⟨tv, ty, decodeTag dir, loc == 1, decodeOrigin orig, locId⟩
  | _ => none

/-- The tag round trip is exact. -/
theorem decode_encode_tag (d : Direction) : decodeTag (encodeTag d) = d := by
  cases d <;> rfl

/-- The origin round trip is exact. -/
theorem decode_encode_origin (o : Origin) : decodeOrigin (encodeOrigin o) = o := by
  cases o <;> rfl

/-- The full round trip is lossless: every field — variable locality,
    direction, origin distinction, and the diagnostic location — survives. -/
theorem decode_encode_lossless (c : ConstraintRepr) :
    decode (encode c) = some c := by
  obtain ⟨tv, ty, dir, loc, orig, locId⟩ := c
  simp only [encode, decode, decode_encode_tag, decode_encode_origin]
  cases loc <;> rfl

/-- Locality is not laundered: a non-local variable stays non-local. -/
theorem locality_preserved (tv ty : Nat) (dir : Direction) (orig : Origin) (locId : Nat) :
    decode (encode ⟨tv, ty, dir, false, orig, locId⟩)
      = some ⟨tv, ty, dir, false, orig, locId⟩ :=
  decode_encode_lossless _

/-- The origin distinction is not collapsed: explicit type arguments and
    value arguments never decode to each other. -/
theorem origins_distinct :
    decodeOrigin (encodeOrigin .explicitTypeArgument) ≠ .valueArgument
    ∧ decodeOrigin (encodeOrigin .valueArgument) ≠ .explicitTypeArgument
    ∧ decodeOrigin (encodeOrigin .integerLiteralDefault) ≠ .other := by
  simp [decodeOrigin, encodeOrigin]

/-- Malformed input is rejected rather than misparsed. -/
theorem decode_malformed_rejected :
    decode [1, 2, 3] = none ∧ decode [] = none := ⟨rfl, rfl⟩

end ParserProofs

/- Original module: ConstraintBoundInsert. -/

-- KUU-4907: non-redundant lower-bound insertion in the constraint solver.
-- A new bound is skipped when an existing bound already covers it (the
-- existing one is a supertype); otherwise every existing bound that the new
-- value subsumes is removed and the new value is appended unless present.

namespace ParserProofs

/-- The bounds surviving insertion of `value`: everything not subsumed by it. -/
def insertFilter (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat) : List Nat :=
  bounds.filter (fun existing => !(sub existing value))

/-- The insertion of `value` into `bounds` under subtype oracle `sub`
    (`sub a b` means `a` is a subtype of `b`): mirrors
    `appendNonRedundantLowerBound` including its `appendUnique` dedup. -/
def insertNonRedundant (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat) : List Nat :=
  if bounds.any (fun existing => sub value existing) then
    bounds
  else if (insertFilter sub bounds value).any (· == value) then
    insertFilter sub bounds value
  else
    insertFilter sub bounds value ++ [value]

/-- When the new bound is already covered, the list is unchanged. -/
theorem insertNonRedundant_covered (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat)
    (h : bounds.any (fun existing => sub value existing) = true) :
    insertNonRedundant sub bounds value = bounds := by
  simp [insertNonRedundant, h]

/-- Every element of the result is either the new value or was already present. -/
theorem insertNonRedundant_mem (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat)
    (x : Nat) (hmem : x ∈ insertNonRedundant sub bounds value) :
    x = value ∨ x ∈ bounds := by
  simp only [insertNonRedundant] at hmem
  split at hmem
  · exact Or.inr hmem
  · split at hmem
    · exact Or.inr (List.mem_filter.mp hmem).1
    · simp only [List.mem_append, List.mem_singleton] at hmem
      cases hmem with
      | inl hh => exact Or.inr (List.mem_filter.mp hh).1
      | inr hh => exact Or.inl hh

/-- No surviving element other than the new value is a subtype of it:
    all subsumed bounds are removed. -/
theorem insertNonRedundant_removes_subsumed (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat)
    (h : bounds.any (fun existing => sub value existing) = false) :
    ∀ existing ∈ insertNonRedundant sub bounds value,
      existing ≠ value → sub existing value = false := by
  intro existing hmem hne
  have key : ∀ y ∈ insertFilter sub bounds value, sub y value = false := by
    intro y hy
    have h2 := (List.mem_filter.mp hy).2
    cases hb : sub y value with
    | false => rfl
    | true =>
        rw [hb] at h2
        contradiction
  by_cases hfresh : (insertFilter sub bounds value).any (· == value) = true
  · have heq : insertNonRedundant sub bounds value = insertFilter sub bounds value := by
      simp [insertNonRedundant, h, hfresh]
    rw [heq] at hmem
    exact key existing hmem
  · have hf : (insertFilter sub bounds value).any (· == value) = false := by
      cases ha : (insertFilter sub bounds value).any (· == value) with
      | false => rfl
      | true => rw [ha] at hfresh; contradiction
    have heq : insertNonRedundant sub bounds value = insertFilter sub bounds value ++ [value] := by
      simp [insertNonRedundant, h, hf]
    rw [heq] at hmem
    simp only [List.mem_append, List.mem_singleton] at hmem
    cases hmem with
    | inl hh => exact key existing hh
    | inr hh => exact absurd hh hne

/-- When the new bound is inserted fresh (not already present), it is the
    last element. -/
theorem insertNonRedundant_appended_last (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat)
    (h : bounds.any (fun existing => sub value existing) = false)
    (hfresh : (insertFilter sub bounds value).any (· == value) = false) :
    (insertNonRedundant sub bounds value).getLast? = some value := by
  simp [insertNonRedundant, h, hfresh]

end ParserProofs

/- Original module: ConstraintBoundPropagation. -/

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

/- Original module: ConstraintSolutionSelection. -/

set_option warningAsError true

namespace ParserProofs.ConstraintSolutionSelection

abbrev TypeKey := UInt32
abbrev CandidateAt := Nat → TypeKey
abbrev IsSubtype := TypeKey → TypeKey → Bool

structure Row where
  explicit : Option TypeKey := none
  hasLower : Bool := false
  hasUpper : Bool := false
  deriving DecidableEq

inductive Decision where
  | selected (candidate : TypeKey)
  | conflictingBounds (lower upper : TypeKey)
  | candidateError (candidate : TypeKey)
  deriving DecidableEq

structure Step where
  row : Nat
  decision : Decision
  deriving DecidableEq

private def chooseBounds (errorType : TypeKey) (rowIndex : Nat) (row : Row)
    (lowerCandidate upperCandidate : CandidateAt) (isSubtype : IsSubtype) : Decision :=
  if row.hasLower then
    let lower := lowerCandidate rowIndex
    if row.hasUpper then
      let upper := upperCandidate rowIndex
      if isSubtype lower upper then
        if lower = errorType then .candidateError lower else .selected lower
      else
        .conflictingBounds lower upper
    else if lower = errorType then
      .candidateError lower
    else
      .selected lower
  else if row.hasUpper then
    let upper := upperCandidate rowIndex
    if upper = errorType then .candidateError upper else .selected upper
  else
    .selected errorType

def chooseRow (errorType : TypeKey) (rowIndex : Nat) (row : Row)
    (lowerCandidate upperCandidate : CandidateAt) (isSubtype : IsSubtype) : Decision :=
  match row.explicit with
  | some explicit =>
    if explicit = errorType then
      chooseBounds errorType rowIndex row lowerCandidate upperCandidate isSubtype
    else
      .selected explicit
  | none => chooseBounds errorType rowIndex row lowerCandidate upperCandidate isSubtype

def selectRows (errorType : TypeKey) (rows : List Row)
    (lowerCandidate upperCandidate : CandidateAt) (isSubtype : IsSubtype) : List Step :=
  go 0 rows
where
  go (rowIndex : Nat) : List Row → List Step
    | [] => []
    | row :: rest =>
      match chooseRow errorType rowIndex row lowerCandidate upperCandidate isSubtype with
      | .selected candidate =>
        { row := rowIndex, decision := .selected candidate } ::
          go (rowIndex + 1) rest
      | .conflictingBounds lower upper =>
        [{ row := rowIndex, decision := .conflictingBounds lower upper }]
      | .candidateError candidate =>
        [{ row := rowIndex, decision := .candidateError candidate }]

theorem explicitBindingWins (errorType explicit : TypeKey) (rowIndex : Nat)
    (row : Row) (lowerCandidate upperCandidate : CandidateAt) (isSubtype : IsSubtype)
    (notError : explicit ≠ errorType) :
    chooseRow errorType rowIndex { row with explicit := some explicit }
      lowerCandidate upperCandidate isSubtype = .selected explicit := by
  simp [chooseRow, notError]

theorem unconstrainedChoosesErrorType (errorType : TypeKey) (rowIndex : Nat)
    (lowerCandidate upperCandidate : CandidateAt) (isSubtype : IsSubtype) :
    chooseRow errorType rowIndex {} lowerCandidate upperCandidate isSubtype =
      .selected errorType := by
  simp [chooseRow, chooseBounds]

theorem lowerOnlyChoosesLUB (errorType candidate : TypeKey) (rowIndex : Nat)
    (upperCandidate : CandidateAt) (isSubtype : IsSubtype) (notError : candidate ≠ errorType) :
    chooseRow errorType rowIndex { hasLower := true } (fun _ => candidate)
      upperCandidate isSubtype = .selected candidate := by
  simp [chooseRow, chooseBounds, notError]

theorem upperOnlyChoosesGLB (errorType candidate : TypeKey) (rowIndex : Nat)
    (lowerCandidate : CandidateAt) (isSubtype : IsSubtype) (notError : candidate ≠ errorType) :
    chooseRow errorType rowIndex { hasUpper := true } lowerCandidate
      (fun _ => candidate) isSubtype = .selected candidate := by
  simp [chooseRow, chooseBounds, notError]

theorem compatibleBoundsChooseLowerLUB (errorType lower upper : TypeKey) (rowIndex : Nat)
    (isSubtype : IsSubtype) (compatible : isSubtype lower upper = true)
    (notError : lower ≠ errorType) :
    chooseRow errorType rowIndex { hasLower := true, hasUpper := true }
      (fun _ => lower) (fun _ => upper) isSubtype = .selected lower := by
  simp [chooseRow, chooseBounds, compatible, notError]

theorem conflictingBoundsFailBeforeCandidateError (errorType upper : TypeKey) (rowIndex : Nat)
    (isSubtype : IsSubtype) (conflict : isSubtype errorType upper = false) :
    chooseRow errorType rowIndex { hasLower := true, hasUpper := true }
      (fun _ => errorType) (fun _ => upper) isSubtype =
        .conflictingBounds errorType upper := by
  simp [chooseRow, chooseBounds, conflict]

theorem compatibleErrorCandidateFails (errorType upper : TypeKey) (rowIndex : Nat)
    (isSubtype : IsSubtype) (compatible : isSubtype errorType upper = true) :
    chooseRow errorType rowIndex { hasLower := true, hasUpper := true }
      (fun _ => errorType) (fun _ => upper) isSubtype = .candidateError errorType := by
  simp [chooseRow, chooseBounds, compatible]

theorem selectRowsStopsAtFirstFailure (errorType lower upper : TypeKey)
    (isSubtype : IsSubtype) (compatible : isSubtype lower upper = true)
    (conflict : isSubtype lower errorType = false) (notError : lower ≠ errorType) :
    selectRows errorType
      [{ hasLower := true, hasUpper := true },
       { hasLower := true, hasUpper := true },
       { hasLower := true }]
      (fun _ => lower)
      (fun row => if row = 0 then upper else errorType)
      isSubtype =
        [{ row := 0, decision := .selected lower },
         { row := 1, decision := .conflictingBounds lower errorType }] := by
  simp [selectRows, selectRows.go, chooseRow, chooseBounds, compatible, conflict, notError]

end ParserProofs.ConstraintSolutionSelection

/- Original module: ConstructorInferenceDiagnostic. -/

set_option warningAsError true

namespace ParserProofs.ConstructorInferenceDiagnostic

structure ParameterFacts where
  selfSubstitution : Bool
  capturedEnclosing : Bool
  activeBuilderInference : Bool
  lexical : Bool

structure Evidence where
  expectedType : Bool
  explicitType : Bool
  argument : Bool

def needsDiagnostic (facts : ParameterFacts) (evidence : Unit → Evidence) : Bool :=
  if !facts.selfSubstitution || facts.capturedEnclosing || facts.activeBuilderInference then
    false
  else if facts.lexical then
    let sources := evidence ()
    !(sources.expectedType || sources.explicitType || sources.argument)
  else
    true

def firstDiagnostic (facts : Nat → ParameterFacts) (evidence : Nat → Evidence)
    (index : Nat) : Nat → Option Nat
  | 0 => none
  | count + 1 =>
    if needsDiagnostic (facts index) (fun _ => evidence index) then some index
    else firstDiagnostic facts evidence (index + 1) count

theorem firstDiagnostic_some_iff (facts : Nat → ParameterFacts) (evidence : Nat → Evidence)
    (count start selected : Nat) :
    firstDiagnostic facts evidence start count = some selected ↔
      start ≤ selected ∧ selected < start + count ∧
      needsDiagnostic (facts selected) (fun _ => evidence selected) = true ∧
      (∀ prior, start ≤ prior → prior < selected →
        needsDiagnostic (facts prior) (fun _ => evidence prior) = false) := by
  induction count generalizing start with
  | zero =>
    constructor
    · simp [firstDiagnostic]
    · rintro ⟨lower, upper, _, _⟩
      omega
  | succ count ih =>
    unfold firstDiagnostic
    split
    next diagnostic =>
      constructor
      · intro found
        cases found
        exact ⟨Nat.le_refl _, by omega, diagnostic, by omega⟩
      · rintro ⟨lower, _, _, earlier⟩
        have equal : start = selected := by
          by_cases equal : start = selected
          · exact equal
          · have rejected := earlier start (Nat.le_refl _) (by omega)
            simp [diagnostic] at rejected
        rw [equal]
    next notDiagnostic =>
      have accepted : needsDiagnostic (facts start) (fun _ => evidence start) = false := by
        simpa using notDiagnostic
      rw [ih]
      constructor
      · rintro ⟨lower, upper, diagnostic, earlier⟩
        refine ⟨by omega, by omega, diagnostic, ?_⟩
        intro prior lowerPrior upperPrior
        by_cases equal : prior = start
        · simpa [equal] using accepted
        · exact earlier prior (by omega) upperPrior
      · rintro ⟨lower, upper, diagnostic, earlier⟩
        have different : selected ≠ start := by
          intro equal
          exact notDiagnostic (equal ▸ diagnostic)
        exact ⟨by omega, by omega, diagnostic, fun prior lowerPrior upperPrior =>
          earlier prior (by omega) upperPrior⟩

end ParserProofs.ConstructorInferenceDiagnostic

/- Original module: IncrementDecrementInference. -/

namespace ParserProofs.IncrementDecrementInference

inductive Receiver where
  | builtinNumeric
  | otherPrimitive
  | errorType
  | other
  deriving DecidableEq

inductive OperatorStatus where
  | pending
  | missing
  | diagnosed
  | incompatibleResult
  | compatibleErrorResult
  | compatibleResult
  deriving DecidableEq

inductive Action where
  | continueCompoundAssignment
  | resolveOperator
  | applyBuiltinValue
  | applyOperatorValue
  | applyOperatorUnit
  | rejectImmutable
  | rejectMissingOperator
  | rejectOperatorResult
  | emitOperatorDiagnostic
  deriving DecidableEq

def decide (receiver : Receiver) (operatorStatus : OperatorStatus)
    (isMutable returnsValue : Bool) : Action :=
  if receiver = .builtinNumeric then
    if !isMutable then .rejectImmutable
    else if returnsValue then .applyBuiltinValue
    else .continueCompoundAssignment
  else
    match operatorStatus with
    | .pending => .resolveOperator
    | .missing =>
      if receiver = .other then .rejectMissingOperator else .continueCompoundAssignment
    | .diagnosed => .emitOperatorDiagnostic
    | .incompatibleResult => .rejectOperatorResult
    | .compatibleErrorResult =>
      if returnsValue then .applyOperatorValue
      else if isMutable then .applyOperatorUnit
      else .rejectImmutable
    | .compatibleResult =>
      if !isMutable then .rejectImmutable
      else if returnsValue then .applyOperatorValue
      else .applyOperatorUnit

theorem builtin_does_not_resolve_operator (status : OperatorStatus) (mutable value : Bool) :
    decide .builtinNumeric status mutable value ≠ .resolveOperator := by
  cases mutable <;> cases value <;> simp [decide]

theorem mutable_builtin_statement_continues (status : OperatorStatus) :
    decide .builtinNumeric status true false = .continueCompoundAssignment := by
  rfl

theorem other_receiver_requires_operator (status : OperatorStatus)
    (h : status = .pending ∨ status = .missing) (mutable value : Bool) :
    decide .other status mutable value = .resolveOperator ∨
    decide .other status mutable value = .rejectMissingOperator := by
  rcases h with rfl | rfl
  · exact Or.inl rfl
  · exact Or.inr rfl

theorem invalid_operator_result_precedes_reassignment (receiver : Receiver)
    (h : receiver ≠ .builtinNumeric) (mutable value : Bool) :
    decide receiver .incompatibleResult mutable value = .rejectOperatorResult := by
  simp [decide, h]

theorem resolver_diagnostic_precedes_reassignment (receiver : Receiver)
    (h : receiver ≠ .builtinNumeric) (mutable value : Bool) :
    decide receiver .diagnosed mutable value = .emitOperatorDiagnostic := by
  simp [decide, h]

theorem compatible_operator_expression_uses_result (receiver : Receiver)
    (h : receiver ≠ .builtinNumeric) :
    decide receiver .compatibleResult true true = .applyOperatorValue := by
  simp [decide, h]

theorem compatible_operator_statement_uses_unit (receiver : Receiver)
    (h : receiver ≠ .builtinNumeric) :
    decide receiver .compatibleResult true false = .applyOperatorUnit := by
  simp [decide, h]

end ParserProofs.IncrementDecrementInference

/- Original module: InferredFunctionReturns. -/

set_option warningAsError true

/-!
Decision procedures for speculative inferred function-return checking.

The Swift driver owns the mutable symbol sets and diagnostic engine.  These
pure functions decide only which transition applies to one snapshot, so their
equivalence proofs can pin down the state contract without modelling the
resolver callback.
-/

namespace ParserProofs.InferredFunctionReturns

inductive StartAction where
  | skip
  | eager
  deriving Repr, DecidableEq

structure StartState where
  isRegistered : Bool
  isChecked : Bool
  isChecking : Bool
  isDeferred : Bool
  deriving Repr, DecidableEq

/-- Eager checking starts exactly for a registered function that is neither
complete nor already on the checking stack.  Deferral is deliberately not a
veto: entering the resolver clears that mark and gives the body another chance. -/
def chooseStart (state : StartState) : StartAction :=
  if state.isRegistered && !state.isChecked && !state.isChecking then
    .eager
  else
    .skip

theorem chooseStart_eq_eager_iff (state : StartState) :
    chooseStart state = .eager ↔
      state.isRegistered = true ∧ state.isChecked = false ∧ state.isChecking = false := by
  simp [chooseStart]

theorem chooseStart_ignores_deferred (state : StartState) (deferred : Bool) :
    chooseStart { state with isDeferred := deferred } = chooseStart state := by
  cases state
  cases deferred <;> simp [chooseStart]

inductive ProbeAction where
  | keep
  | rollback
  deriving Repr, DecidableEq

structure ProbeState where
  hasError : Bool
  hasRecursiveError : Bool
  deriving Repr, DecidableEq

/-- A speculative probe is rolled back only when it produced at least one
error and none of those errors is the recursive-inference diagnostic. -/
def chooseProbe (state : ProbeState) : ProbeAction :=
  if state.hasError && !state.hasRecursiveError then
    .rollback
  else
    .keep

theorem chooseProbe_eq_rollback_iff (state : ProbeState) :
    chooseProbe state = .rollback ↔ state.hasError = true ∧ state.hasRecursiveError = false := by
  simp [chooseProbe]

theorem chooseProbe_without_error_keeps (state : ProbeState)
    (noError : state.hasError = false) :
    chooseProbe state = .keep := by
  simp [chooseProbe, noError]

inductive RecursionAction where
  | inactive
  | deferOnly
  | deferAndDiagnose
  deriving Repr, DecidableEq

structure RecursionState where
  isRegistered : Bool
  isChecking : Bool
  hasDuplicateDiagnostic : Bool
  deriving Repr, DecidableEq

/-- Recursive-cycle handling is active only for a registered function already
on the checking stack.  Activation always defers the active inference sets;
the diagnostic itself is emitted only when the same range does not already carry it. -/
def chooseRecursion (state : RecursionState) : RecursionAction :=
  if state.isRegistered && state.isChecking then
    if state.hasDuplicateDiagnostic then
      .deferOnly
    else
      .deferAndDiagnose
  else
    .inactive

theorem chooseRecursion_eq_deferAndDiagnose_iff (state : RecursionState) :
    chooseRecursion state = .deferAndDiagnose ↔
      state.isRegistered = true ∧ state.isChecking = true ∧ state.hasDuplicateDiagnostic = false := by
  cases state with
  | mk registered checking duplicate =>
    cases registered <;> cases checking <;> cases duplicate <;> simp [chooseRecursion]

theorem chooseRecursion_eq_deferOnly_iff (state : RecursionState) :
    chooseRecursion state = .deferOnly ↔
      state.isRegistered = true ∧ state.isChecking = true ∧ state.hasDuplicateDiagnostic = true := by
  cases state with
  | mk registered checking duplicate =>
    cases registered <;> cases checking <;> cases duplicate <;> simp [chooseRecursion]

theorem chooseRecursion_inactive_unless_registered_and_checking (state : RecursionState)
    (blocked : state.isRegistered = false ∨ state.isChecking = false) :
    chooseRecursion state = .inactive := by
  rcases blocked with h | h <;> simp [chooseRecursion, h]

end ParserProofs.InferredFunctionReturns

/- Original module: GlbDecision. -/

-- KUU-4902: greatest-lower-bound result selection over a finite set of
-- concrete types. The result is a subtype of every input; exactness of the
-- minimum is proved for the decision fragment, with the intersection-type
-- fallthrough documented as the approximate case.

namespace ParserProofs

/-- The GLB result shape for a finite input set. -/
inductive GlbResult where
  /-- empty input: the error type -/
  | errorType
  /-- all inputs equal: that single type -/
  | singleType
  /-- inputs include `Nothing` and `Nothing?` is a subtype of every input:
      the nullable bottom -/
  | nullableNothing
  /-- inputs include `Nothing` without the nullable-bottom condition:
      the bottom type -/
  | nothing
  /-- otherwise: the intersection of all inputs (approximate GLB) -/
  | intersection

/-- The GLB selection mirroring `glb`: exact for empty, homogeneous and
    bottom-containing inputs; the intersection fallthrough is the approximate
    case (it is a lower bound but not necessarily the greatest one). -/
def glbSelect (isEmpty allEqual containsNothing containsNullableNothing nullableNothingSubsumesAll : Bool) :
    GlbResult :=
  if isEmpty then .errorType
  else if allEqual then .singleType
  else if containsNothing then
    if containsNullableNothing && nullableNothingSubsumesAll then .nullableNothing
    else .nothing
  else .intersection

/-- The result for empty input is always the error type. -/
theorem glb_empty_error (allEqual containsNothing containsNullableNothing nullableNothingSubsumesAll : Bool) :
    glbSelect true allEqual containsNothing containsNullableNothing nullableNothingSubsumesAll = .errorType := rfl

/-- A homogeneous non-empty set yields the single type exactly. -/
theorem glb_single_exact :
    glbSelect false true false false false = .singleType := rfl

/-- Homogeneity dominates the bottom cases: inputs that are all `Nothing`
    still yield the single type. -/
theorem glb_all_equal_dominates (containsNothing containsNullableNothing nullableNothingSubsumesAll : Bool) :
    glbSelect false true containsNothing containsNullableNothing nullableNothingSubsumesAll = .singleType := rfl

/-- Without `Nothing` among the inputs the result is the approximate
    intersection; exactness there is out of scope of this fragment. -/
theorem glb_intersection_approximate (nullableNothingSubsumesAll : Bool) :
    glbSelect false false false true nullableNothingSubsumesAll = .intersection := rfl

/-- The nullable bottom requires both the presence of `Nothing?` and its
    subsumption of every input. -/
theorem glb_nullable_nothing_requires_subsumption :
    glbSelect false false true true true = .nullableNothing ∧
    glbSelect false false true true false = .nothing ∧
    glbSelect false false true false true = .nothing := ⟨rfl, rfl, rfl⟩

end ParserProofs

/- Original module: TypeVariableSearch. -/

namespace ParserProofs.TypeVariableSearch

structure Node where
  isMappedParameter : Bool := false
  isCaptured : Bool := false
  children : List Nat := []

def Node.isMatch (node : Node) : Bool :=
  node.isMappedParameter && !node.isCaptured

theorem Node.isMatch_iff (node : Node) :
    node.isMatch = true ↔ node.isMappedParameter = true ∧ node.isCaptured = false := by
  simp [isMatch]

@[specialize] def containsWith [Monad m] (load : Nat → m Node) (root : UInt32) : m Bool := do
  let edges (id : Nat) : ExceptT Unit m (List Nat) := do
    let node ← liftM (load id)
    if node.isMatch then throw ()
    return node.children
  -- Every node identifier is a 32-bit TypeID, so these bounds cannot truncate the walk.
  let result ← (NominalLayoutOrder.planWith edges (fun _ _ => pure ())
    [root.toNat] UInt32.size UInt32.size).run
  return match result with
  | .error () => true
  | .ok _ => false

end ParserProofs.TypeVariableSearch

/- Original module: NestedCallExpectedType. -/

set_option warningAsError true

namespace ParserProofs.NestedCallExpectedType

inductive Shape where
  | any
  | nullableAny
  | nominal (symbol : UInt32) (arity : Nat)
  | other

inductive Projection where
  | invariant (type : UInt32)
  | covariant (type : UInt32)
  | contravariant (type : UInt32)
  | star

def Projection.type? : Projection → Option UInt32
  | .invariant type | .covariant type | .contravariant type => some type
  | .star => none

def Shape.isAny : Shape → Bool
  | .any | .nullableAny => true
  | _ => false

structure TypeView (m : Type → Type) where
  shape : UInt32 → m Shape
  argument : UInt32 → Nat → m Projection

def refines [Monad m] (view : TypeView m)
    (inferred expected : UInt32) (inferredShape expectedShape : Shape) : Nat → m Bool
  | 0 => pure false
  | fuel + 1 => do
    let .nominal inferredSymbol inferredArity := inferredShape | return false
    let .nominal expectedSymbol expectedArity := expectedShape | return false
    if inferredSymbol != expectedSymbol || inferredArity != expectedArity then
      return false
    for index in [:inferredArity] do
      let some inferredType := (← view.argument inferred index).type? | continue
      let some expectedType := (← view.argument expected index).type? | continue
      let inferredChild ← view.shape inferredType
      if inferredChild.isAny then
        if !(← view.shape expectedType).isAny then
          return true
      else if let .nominal .. := inferredChild then
        if ← refines view inferredType expectedType inferredChild (← view.shape expectedType) fuel then
          return true
    return false

def refinesAnyArgument [Monad m] (view : TypeView m) (inferred expected : UInt32) : m Bool := do
  refines view inferred expected (← view.shape inferred) (← view.shape expected) 4

inductive CandidateSource where
  | original
  | linkedHashMap

structure ConcretePlan where
  source : CandidateSource
  invariantArguments : Array UInt32

def candidateSource [Monad m] (original : Shape) (boundArity : Nat)
    (isLinkedHashMapConstructor : m Bool) : m (Option CandidateSource) := do
  match original with
  | .nominal _ arity =>
    return if arity == boundArity then some .original else none
  | .any =>
    if boundArity != 2 then
      return none
    if ← isLinkedHashMapConstructor then
      return some .linkedHashMap
    return none
  | .nullableAny | .other => return none

def concretePlan [Monad m] (view : TypeView m) (original bound : UInt32)
    (isLinkedHashMapConstructor : m Bool) : m (Option ConcretePlan) := do
  let .nominal _ boundArity ← view.shape bound | return none
  let some source ← candidateSource (← view.shape original) boundArity isLinkedHashMapConstructor
    | return none
  let mut arguments := #[]
  for index in [:boundArity] do
    let some type := (← view.argument bound index).type? | return none
    arguments := arguments.push type
  return some ⟨source, arguments⟩

theorem refines_at_limit [Monad m] (view : TypeView m) (inferred expected : UInt32)
    (inferredShape expectedShape : Shape) :
    refines view inferred expected inferredShape expectedShape 0 = pure false := rfl

theorem linked_hash_map_source_iff (original : Shape) (arity : Nat) (constructor : Bool) :
    (candidateSource (m := Id) original arity constructor = some .linkedHashMap) ↔
      (match original with | .any => True | _ => False) ∧ arity = 2 ∧ constructor = true := by
  cases original with
  | any => by_cases h : arity = 2 <;> cases constructor <;> simp [candidateSource, h]
  | nullableAny | other => simp [candidateSource]
  | nominal symbol originalArity =>
    by_cases h : originalArity = arity
    · simp [candidateSource, h]
      intro collision
      cases collision
    · simp [candidateSource, h]

end ParserProofs.NestedCallExpectedType

/- Original module: IndexedLiteralExpectedType. -/

set_option warningAsError true

-- Pure rules for integer literal expected-type selection in indexed access.
--
-- Mirrors the two adaptations in LocalDeclTypeChecker+IndexedAccessAndAssign:
-- the contextual adaptation of a bare or signed integer literal index to the
-- sole shape-matching get()/set() candidate's non-Int integer primitive
-- parameter, and the source-element adaptation of an integer literal written
-- through a direct unchecked Array<Any> view.

namespace ParserProofs.IndexedLiteralExpectedType

/-- Primitive kinds in the declaration order of Swift's PrimitiveType enum. -/
inductive PrimitiveKind where
  | boolean | char | int | long | float | double | uint | ulong | ubyte | ushort | byte | short
  deriving DecidableEq, Repr

/-- One-based wire tag for a primitive kind; zero is reserved for the
    absent or non-primitive fact. -/
def PrimitiveKind.tag : PrimitiveKind → Nat
  | .boolean => 1 | .char => 2 | .int => 3 | .long => 4 | .float => 5 | .double => 6
  | .uint => 7 | .ulong => 8 | .ubyte => 9 | .ushort => 10 | .byte => 11 | .short => 12

def PrimitiveKind.ofTag : Nat → Option PrimitiveKind
  | 1 => some .boolean | 2 => some .char | 3 => some .int | 4 => some .long
  | 5 => some .float | 6 => some .double | 7 => some .uint | 8 => some .ulong
  | 9 => some .ubyte | 10 => some .ushort | 11 => some .byte | 12 => some .short
  | _ => none

theorem PrimitiveKind.ofTag_tag (primitive : PrimitiveKind) :
    PrimitiveKind.ofTag primitive.tag = some primitive := by
  cases primitive <;> rfl

theorem PrimitiveKind.tag_injective (a b : PrimitiveKind) (h : a.tag = b.tag) : a = b := by
  cases a <;> cases b <;> first | rfl | simp_all [tag]

/-- Per-candidate facts extracted from the semantic model: whether the
    candidate carries a function signature, how many parameters the signature
    declares, and the primitive kind of the non-nullable parameter type at the
    indexed position when that position is in range and primitive. -/
structure CandidateFacts where
  hasSignature : Bool
  paramCount : Nat
  primitive : Option PrimitiveKind
  deriving DecidableEq, Repr

/-- A candidate shapes the literal adaptation only when its signature is
    available and the indexed position names one of its parameters. -/
def eligible (parameterIndex : Nat) (candidate : CandidateFacts) : Bool :=
  candidate.hasSignature && parameterIndex < candidate.paramCount

/-- Non-Int integer primitives whose sole-candidate parameter type narrows a
    contextual integer literal index. Int itself is absent because the literal
    already defaults to it, and the remaining primitives never steer the
    adaptation. -/
def contextualNarrows : PrimitiveKind → Bool
  | .long | .uint | .ulong | .byte | .short => true
  | _ => false

/-- Source element primitives whose array type contextualizes an integer
    literal written through a direct unchecked Array view. -/
def viewNarrows : PrimitiveKind → Bool
  | .byte | .short | .int | .long => true
  | _ => false

/-- The literal index adapts to the single eligible candidate's parameter
    primitive when that primitive belongs to the narrowing set; zero or
    several eligible candidates, a non-primitive parameter, and a non-literal
    index all leave the literal at its default type. -/
def contextualExpectedType (isLiteral : Bool) (parameterIndex : Nat)
    (candidates : List CandidateFacts) : Option PrimitiveKind :=
  if isLiteral then
    match candidates.filter (eligible parameterIndex) with
    | [only] =>
      match only.primitive with
      | some primitive => if contextualNarrows primitive then some primitive else none
      | none => none
    | _ => none
  else none

/-- Facts for the unchecked Array view adaptation, one per guard of the
    original semantic chain: the written value is a contextualizable integer
    literal, the receiver expression is an unsafe cast whose operand carries a
    bound type, that type is the Kotlin Array class whose element type is a
    primitive, and the view itself is a Kotlin Array whose non-nullable
    element type is Any. -/
structure ViewFacts where
  valueIsLiteral : Bool
  receiverIsUnsafeCast : Bool
  castOperandHasType : Bool
  sourceIsKotlinArray : Bool
  sourcePrimitive : Option PrimitiveKind
  viewIsKotlinArray : Bool
  viewElementIsNonNullAny : Bool
  deriving DecidableEq, Repr

/-- The view adaptation fires only when every gate holds and the source
    element primitive belongs to the view narrowing set. -/
def uncheckedViewExpectedType (facts : ViewFacts) : Option PrimitiveKind :=
  if facts.valueIsLiteral && facts.receiverIsUnsafeCast && facts.castOperandHasType &&
      facts.sourceIsKotlinArray && facts.viewIsKotlinArray && facts.viewElementIsNonNullAny then
    match facts.sourcePrimitive with
    | some primitive => if viewNarrows primitive then some primitive else none
    | none => none
  else none

-- Contextual adaptation rules.

theorem contextual_none_without_literal (parameterIndex : Nat) (candidates : List CandidateFacts) :
    contextualExpectedType false parameterIndex candidates = none := rfl

theorem contextual_none_without_unique_eligible (isLiteral : Bool) (parameterIndex : Nat)
    (candidates : List CandidateFacts)
    (count : (candidates.filter (eligible parameterIndex)).length ≠ 1) :
    contextualExpectedType isLiteral parameterIndex candidates = none := by
  simp only [contextualExpectedType]
  split
  · split
    · rename_i only shape
      exfalso
      apply count
      rw [shape]
      rfl
    · rfl
  · rfl

theorem contextual_none_without_primitive (isLiteral : Bool) (parameterIndex : Nat)
    (only : CandidateFacts) (candidates : List CandidateFacts)
    (shape : candidates.filter (eligible parameterIndex) = [only])
    (noPrimitive : only.primitive = none) :
    contextualExpectedType isLiteral parameterIndex candidates = none := by
  simp [contextualExpectedType, shape, noPrimitive]

theorem contextual_accepts_narrowing_literal (parameterIndex : Nat)
    (only : CandidateFacts) (candidates : List CandidateFacts) (primitive : PrimitiveKind)
    (shape : candidates.filter (eligible parameterIndex) = [only])
    (kind : only.primitive = some primitive)
    (narrows : contextualNarrows primitive = true) :
    contextualExpectedType true parameterIndex candidates = some primitive := by
  simp [contextualExpectedType, shape, kind, narrows]

theorem contextual_rejects_non_narrowing_primitive (isLiteral : Bool) (parameterIndex : Nat)
    (only : CandidateFacts) (candidates : List CandidateFacts) (primitive : PrimitiveKind)
    (shape : candidates.filter (eligible parameterIndex) = [only])
    (kind : only.primitive = some primitive)
    (narrows : contextualNarrows primitive = false) :
    contextualExpectedType isLiteral parameterIndex candidates = none := by
  simp [contextualExpectedType, shape, kind, narrows]

/-- Full characterization: the adaptation yields exactly the narrowing
    primitive of a unique eligible candidate's parameter for a literal index. -/
theorem contextual_iff (isLiteral : Bool) (parameterIndex : Nat)
    (candidates : List CandidateFacts) (primitive : PrimitiveKind) :
    contextualExpectedType isLiteral parameterIndex candidates = some primitive ↔
      isLiteral = true ∧ contextualNarrows primitive = true ∧
        ∃ only, candidates.filter (eligible parameterIndex) = [only] ∧ only.primitive = some primitive := by
  constructor
  · intro result
    simp only [contextualExpectedType] at result
    split at result
    · rename_i lit
      split at result
      · rename_i only shape
        split at result
        · rename_i primitive' kind
          split at result
          · rename_i narrows
            simp only [Option.some.injEq] at result
            subst result
            exact ⟨lit, narrows, only, shape, kind⟩
          · contradiction
        · contradiction
      · contradiction
    · contradiction
  · intro hypothesis
    obtain ⟨lit, narrows, only, shape, kind⟩ := hypothesis
    subst lit
    exact contextual_accepts_narrowing_literal parameterIndex only candidates primitive shape kind narrows

theorem contextual_ineligible_candidates_are_irrelevant (isLiteral : Bool) (parameterIndex : Nat)
    (candidates extras : List CandidateFacts)
    (ineligible : ∀ candidate, candidate ∈ extras → eligible parameterIndex candidate = false) :
    contextualExpectedType isLiteral parameterIndex (candidates ++ extras) =
      contextualExpectedType isLiteral parameterIndex candidates := by
  simp only [contextualExpectedType]
  have filtered : (candidates ++ extras).filter (eligible parameterIndex) =
      candidates.filter (eligible parameterIndex) := by
    rw [List.filter_append]
    have empty : extras.filter (eligible parameterIndex) = [] := by
      rw [List.filter_eq_nil_iff]
      intro candidate membership
      simp [ineligible candidate membership]
    rw [empty, List.append_nil]
  rw [filtered]

-- Narrowing-set facts.

theorem contextual_narrowing_set (primitive : PrimitiveKind) :
    contextualNarrows primitive = true ↔
      primitive = .long ∨ primitive = .uint ∨ primitive = .ulong ∨ primitive = .byte ∨ primitive = .short := by
  cases primitive <;> simp [contextualNarrows]

theorem view_narrowing_set (primitive : PrimitiveKind) :
    viewNarrows primitive = true ↔
      primitive = .byte ∨ primitive = .short ∨ primitive = .int ∨ primitive = .long := by
  cases primitive <;> simp [viewNarrows]

/-- The two adaptations deliberately disagree: a bare Int source element
    narrows a literal written through the view, while an Int index parameter
    never steers the index adaptation, and the unsigned index narrowing kinds
    never fire for the view. -/
theorem narrowing_sets_asymmetric :
    viewNarrows .int = true ∧ contextualNarrows .int = false ∧
      contextualNarrows .uint = true ∧ viewNarrows .uint = false ∧
        contextualNarrows .ulong = true ∧ viewNarrows .ulong = false ∧
          contextualNarrows .ubyte = false ∧ viewNarrows .ubyte = false ∧
            contextualNarrows .ushort = false ∧ viewNarrows .ushort = false :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

-- Unchecked view adaptation rules.

theorem view_none_when_any_gate_fails (facts : ViewFacts)
    (gate : (facts.valueIsLiteral && facts.receiverIsUnsafeCast && facts.castOperandHasType &&
      facts.sourceIsKotlinArray && facts.viewIsKotlinArray && facts.viewElementIsNonNullAny) = false) :
    uncheckedViewExpectedType facts = none := by
  simp [uncheckedViewExpectedType, gate]

theorem and6_true {a b c d e f : Bool}
    (conjunction : (a && b && c && d && e && f) = true) :
    a = true ∧ b = true ∧ c = true ∧ d = true ∧ e = true ∧ f = true := by
  cases a <;> cases b <;> cases c <;> cases d <;> cases e <;> cases f <;> simp_all

theorem view_accepts_narrowing_primitive (facts : ViewFacts) (primitive : PrimitiveKind)
    (gates : facts.valueIsLiteral = true ∧ facts.receiverIsUnsafeCast = true ∧
      facts.castOperandHasType = true ∧ facts.sourceIsKotlinArray = true ∧
        facts.viewIsKotlinArray = true ∧ facts.viewElementIsNonNullAny = true)
    (kind : facts.sourcePrimitive = some primitive)
    (narrows : viewNarrows primitive = true) :
    uncheckedViewExpectedType facts = some primitive := by
  obtain ⟨lit, cast, bound, sourceArray, viewArray, viewAny⟩ := gates
  simp [uncheckedViewExpectedType, lit, cast, bound, sourceArray, viewArray, viewAny, kind, narrows]

theorem view_rejects_non_narrowing_primitive (facts : ViewFacts) (primitive : PrimitiveKind)
    (gates : facts.valueIsLiteral = true ∧ facts.receiverIsUnsafeCast = true ∧
      facts.castOperandHasType = true ∧ facts.sourceIsKotlinArray = true ∧
        facts.viewIsKotlinArray = true ∧ facts.viewElementIsNonNullAny = true)
    (kind : facts.sourcePrimitive = some primitive)
    (narrows : viewNarrows primitive = false) :
    uncheckedViewExpectedType facts = none := by
  obtain ⟨lit, cast, bound, sourceArray, viewArray, viewAny⟩ := gates
  simp [uncheckedViewExpectedType, lit, cast, bound, sourceArray, viewArray, viewAny, kind, narrows]

/-- Full characterization of the view adaptation. -/
theorem view_iff (facts : ViewFacts) (primitive : PrimitiveKind) :
    uncheckedViewExpectedType facts = some primitive ↔
      facts.valueIsLiteral = true ∧ facts.receiverIsUnsafeCast = true ∧
        facts.castOperandHasType = true ∧ facts.sourceIsKotlinArray = true ∧
          facts.viewIsKotlinArray = true ∧ facts.viewElementIsNonNullAny = true ∧
            facts.sourcePrimitive = some primitive ∧ viewNarrows primitive = true := by
  constructor
  · intro result
    simp only [uncheckedViewExpectedType] at result
    split at result
    · rename_i conjunction
      split at result
      · rename_i primitive' kind
        split at result
        · rename_i narrows
          simp only [Option.some.injEq] at result
          subst result
          obtain ⟨lit, cast, bound, sourceArray, viewArray, viewAny⟩ := and6_true conjunction
          exact ⟨lit, cast, bound, sourceArray, viewArray, viewAny, kind, narrows⟩
        · contradiction
      · contradiction
    · contradiction
  · intro hypothesis
    obtain ⟨lit, cast, bound, sourceArray, viewArray, viewAny, kind, narrows⟩ := hypothesis
    exact view_accepts_narrowing_primitive facts primitive
      ⟨lit, cast, bound, sourceArray, viewArray, viewAny⟩ kind narrows

end ParserProofs.IndexedLiteralExpectedType

/- Original module: CompoundContextualArgument. -/

set_option warningAsError true

namespace ParserProofs.CompoundContextualArgument

/-- The use-site projection shape of a type argument. `input` is Lean's spelling
    of Kotlin's `in` projection. -/
inductive ProjectionKind where
  | invariant
  | out
  | input
  | star
  deriving DecidableEq

/-- Oracle facts for one zipped pair of original and expected type arguments.
    `projectionsEqual` is exact `TypeArg` equality from Swift; the payload oracle
    is queried only for non-star original projections. -/
structure ProjectionFact where
  original : ProjectionKind
  expected : ProjectionKind
  payloadContainsNothing : Bool
  projectionsEqual : Bool
  deriving DecidableEq

/-- The compound-assignment projection compatibility rule. Star projections keep
    exact equality; every non-star payload may instead be accepted when it still
    contains `Nothing`, regardless of the expected projection's variance. -/
def projectionMatches (fact : ProjectionFact) : Bool :=
  match fact.original with
  | .star => fact.projectionsEqual
  | _ => fact.payloadContainsNothing || fact.projectionsEqual

/-- Swift-side availability facts for one operator candidate. The expected type
    is meaningful only when the relevant parameter or concrete-expected-type
    flag is set. -/
structure CandidateFact where
  hasUnarySignature : Bool
  hasParameterType : Bool
  typeVariableFree : Bool
  hasConcreteExpectedType : Bool
  hasClassTypePair : Bool
  expectedType : Nat
  projections : List ProjectionFact
  deriving DecidableEq

/-- A candidate contributes its parameter type directly when the original
    argument is the error type. Otherwise it must have a concrete expected type,
    a class-type pair, and compatible zipped projections. -/
def candidateExpectedType (originalIsError : Bool) (candidate : CandidateFact) : Option Nat :=
  if !candidate.hasUnarySignature || !candidate.hasParameterType || !candidate.typeVariableFree then
    none
  else if originalIsError then
    some candidate.expectedType
  else if candidate.hasConcreteExpectedType && candidate.hasClassTypePair &&
      candidate.projections.all projectionMatches then
    some candidate.expectedType
  else
    none

def insertExpectedType (type : Nat) (acc : List Nat) : List Nat :=
  if acc.any (· == type) then acc else type :: acc

/-- Set-like collection of candidate expected types. Duplicate type IDs collapse
    before the cardinality check. -/
def collectExpectedTypes (originalIsError : Bool) (candidates : List CandidateFact) : List Nat :=
  candidates.foldl (init := []) fun acc candidate =>
    match candidateExpectedType originalIsError candidate with
    | some type => insertExpectedType type acc
    | none => acc

/-- The contextual retry may steer inference only when the collected expected
    types converge to exactly one type ID. -/
def uniqueExpectedType (originalIsError : Bool) (candidates : List CandidateFact) : Option Nat :=
  match collectExpectedTypes originalIsError candidates with
  | [type] => some type
  | _ => none

/-- The side-condition that makes a nested call worth reconsidering before any
    operator candidate is inspected. -/
def contextualEligibility (isInferableNestedCall originalIsError originalContainsNothing : Bool) : Bool :=
  isInferableNestedCall && (originalIsError || originalContainsNothing)

/-- The full gate for performing nested-call re-inference. A clean original
    resolution suppresses the retry even when all other facts hold. -/
def shouldRetryNestedCall (eligible hasCandidates originalResolutionClean : Bool) : Bool :=
  eligible && hasCandidates && !originalResolutionClean

/-- Removed nested-argument diagnostics are restored only when the retry neither
    emitted a replacement error nor recovered a non-error type. -/
def shouldRestoreDiagnostics
    (retryEmittedError recoveredIsError recoveredContainsError hasRemovedDiagnostics : Bool) : Bool :=
  !retryEmittedError && (recoveredIsError || recoveredContainsError) && hasRemovedDiagnostics

/-- A valid concrete candidate without projection arguments, used by convergence
    theorems below. -/
def concreteCandidate (type : Nat) : CandidateFact :=
  ⟨true, true, true, true, true, type, []⟩

theorem nothing_payload_overrides_non_star_projection_shape (original expected : ProjectionKind) :
    original ≠ .star →
    projectionMatches ⟨original, expected, true, false⟩ = true := by
  cases original <;> intro h <;> first | contradiction | rfl

theorem exact_projection_matches_without_nothing (original expected : ProjectionKind) :
    projectionMatches ⟨original, expected, false, true⟩ = true := by
  cases original <;> rfl

theorem star_requires_exact_projection (expected : ProjectionKind) :
    projectionMatches ⟨.star, expected, true, false⟩ = false := rfl

theorem non_star_requires_nothing_or_equality (original expected : ProjectionKind) :
    original ≠ .star →
    projectionMatches ⟨original, expected, false, false⟩ = false := by
  cases original <;> intro h <;> first | contradiction | rfl

theorem error_original_uses_parameter_without_projection_check (type : Nat) :
    candidateExpectedType true ⟨true, true, true, false, false, type, []⟩ = some type := rfl

theorem duplicate_expected_types_converge_instance :
    uniqueExpectedType false [concreteCandidate 7, concreteCandidate 7] = some 7 := by
  native_decide

theorem conflicting_expected_types_do_not_converge_instance :
    uniqueExpectedType false [concreteCandidate 7, concreteCandidate 11] = none := by
  native_decide

theorem missing_unary_signature_contributes_no_expected_type (candidate : CandidateFact) :
    candidate.hasUnarySignature = false →
    candidateExpectedType false candidate = none := by
  intro h
  simp [candidateExpectedType, h]

theorem clean_original_resolution_suppresses_retry (eligible hasCandidates : Bool) :
    shouldRetryNestedCall eligible hasCandidates true = false := by
  cases eligible <;> cases hasCandidates <;> rfl

theorem non_inferable_value_is_not_eligible (originalIsError originalContainsNothing : Bool) :
    contextualEligibility false originalIsError originalContainsNothing = false := rfl

theorem retry_emitted_error_suppresses_restore
    (recoveredIsError recoveredContainsError hasRemovedDiagnostics : Bool) :
    shouldRestoreDiagnostics true recoveredIsError recoveredContainsError hasRemovedDiagnostics = false := rfl

theorem failed_quiet_retry_restores_removed_diagnostics :
    shouldRestoreDiagnostics false true false true = true ∧
    shouldRestoreDiagnostics false false true true = true := ⟨rfl, rfl⟩

theorem successful_or_clean_retry_does_not_restore :
    shouldRestoreDiagnostics false false false true = false ∧
    shouldRestoreDiagnostics false true false false = false := ⟨rfl, rfl⟩

end ParserProofs.CompoundContextualArgument

/- Original module: DestinationHOFBound. -/

set_option warningAsError true

namespace ParserProofs.DestinationHOFBound

/-- Destination-taking collection HOFs handled by the member-call fast path.
    The order is part of the typed bridge contract with Swift. -/
inductive Callee where
  | filterTo | filterNotTo | mapTo | flatMapTo | mapNotNullTo
  | mapIndexedTo | mapIndexedNotNullTo | flatMapIndexedTo
  | associateTo | filterIndexedTo | mapKeysTo | mapValuesTo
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
  | .associateTo | .mapKeysTo | .mapValuesTo => true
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
    requiresMutableMap .associateTo isMapReceiver = true ∧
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
