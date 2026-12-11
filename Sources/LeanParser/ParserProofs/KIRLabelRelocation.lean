import Init.Data.List.Sort.Lemmas
import Init.Data.List.Lemmas
import Init.Omega

set_option warningAsError true

namespace ParserProofs.KIRLabelRelocation

/-- The relocation-relevant projection of a KIR instruction. `jump` carries
the raw operand of a `.jump` instruction, which is either a positive local
target or the negative marker of a jump into an enclosing loop scope
(`KIRExternalLoopJump`); `plainTarget` covers `.jumpIfEqual`,
`.jumpIfNotNull`, and `.beginNonLocalReturnScope` targets, which share the
same relocation treatment. -/
inductive RowKind where
  | labelDef
  | jump
  | plainTarget
  deriving DecidableEq

structure Row where
  kind : RowKind
  target : Int
  deriving DecidableEq

/-- `KIRExternalLoopJump.marker(for:)`: a jump into an enclosing scope is
encoded as the negation of its target label. -/
def markerFor (label : Int) : Int := -label

/-- `KIRExternalLoopJump.label(for:)`: decode a marker back to its target;
non-negative operands are plain local targets, not markers. -/
def labelFor (marker : Int) : Option Int :=
  if marker < 0 then some (-marker) else none

theorem labelFor_markerFor (label : Int) (positive : 0 < label) :
    labelFor (markerFor label) = some label := by
  unfold labelFor markerFor
  split
  · next h => simp only [Option.some.injEq]; omega
  · next h => omega

/-- `KIRLabelRelocation.maxLabelID(of:)`: the largest-ID contribution of one
instruction. Marker operands do not contribute their (negative) raw value;
their decoded target is handled separately in `rowIDs`. -/
def maxTargetOf (row : Row) : Option Int :=
  match row.kind with
  | .labelDef => some row.target
  | .jump => if (labelFor row.target).isNone then some row.target else none
  | .plainTarget => some row.target

/-- The labels defined inside the stream under relocation. -/
def locallyDefined (rows : List Row) : List Int :=
  rows.filterMap fun row =>
    match row.kind with
    | .labelDef => some row.target
    | _ => none

/-- The label ids a single instruction contributes to the relocation set.
Local definitions and plain targets always contribute; a jump marker
contributes its decoded target only when that target is defined inside the
same stream, because only then does the definition itself get relocated. -/
def rowIDs (defined : List Int) (row : Row) : List Int :=
  match row.kind with
  | .labelDef | .plainTarget => [row.target]
  | .jump =>
    match labelFor row.target with
    | none => [row.target]
    | some external =>
      if defined.contains external then [external] else []

/-- Remove adjacent duplicates, keeping the first element of each run.
Applied after sorting, where all duplicates are adjacent, so the result is
the duplicate-free sorted id set of the Swift `Set.sorted()` pair. The
comparison uses the head of the already-deduplicated tail; for a sorted
input that head is the first element of the tail itself, so adjacent runs
collapse exactly once. -/
def dedupAdjacent : List Int → List Int
  | [] => []
  | x :: xs =>
    let tail := dedupAdjacent xs
    if tail.head? == some x then tail else x :: tail

theorem mem_dedupAdjacent (id : Int) (ids : List Int) :
    id ∈ dedupAdjacent ids ↔ id ∈ ids := by
  induction ids with
  | nil => rfl
  | cons x xs ih =>
    cases hh : dedupAdjacent xs <;> grind [dedupAdjacent]

/-- The sorted, duplicate-free label id set of the stream, mirroring the
`Set<Int32>` collection plus `sorted()` of the Swift implementation. -/
def collectIDs (rows : List Row) : List Int :=
  let defined := locallyDefined rows
  dedupAdjacent ((rows.flatMap (rowIDs defined)).mergeSort (· ≤ ·))

theorem mem_collectIDs (id : Int) (rows : List Row) :
    id ∈ collectIDs rows ↔ id ∈ rows.flatMap (rowIDs (locallyDefined rows)) := by
  unfold collectIDs
  rw [mem_dedupAdjacent]
  exact List.Perm.mem_iff (List.mergeSort_perm _ _)

/-- Assign consecutive fresh targets, starting at `start`, to the sorted id
list. Mirrors the `mapping[labelID] = nextLabelID; nextLabelID += 1` loop. -/
def assignIDs : List Int → Int → List (Int × Int)
  | [], _ => []
  | id :: rest, next => (id, next) :: assignIDs rest (next + 1)

theorem assignIDs_target_bounds {id t : Int} {ids : List Int} {next : Int}
    (h : (id, t) ∈ assignIDs ids next) :
    next ≤ t ∧ t < next + ids.length := by
  induction ids generalizing next with
  | nil => simp [assignIDs] at h
  | cons head rest ih => grind [assignIDs]

theorem assignIDs_target_unique {a b t : Int} {ids : List Int} {next : Int}
    (ha : (a, t) ∈ assignIDs ids next) (hb : (b, t) ∈ assignIDs ids next) :
    a = b := by
  induction ids generalizing next with
  | nil => simp [assignIDs] at ha
  | cons head rest ih => grind [assignIDs, → assignIDs_target_bounds]

private theorem lookup_mem {entries : List (Int × Int)}
    (h : entries.lookup source = some target) :
    (source, target) ∈ entries := by
  obtain ⟨before, after, rfl, _⟩ := List.lookup_eq_some_iff.mp h
  exact List.mem_append_right _ (List.mem_cons_self)

/-- The mapping is injective: two distinct source labels never share a
fresh target, so relocation cannot create a label collision. -/
theorem assignIDs_injective {a b t : Int} {ids : List Int} {next : Int}
    (ha : (assignIDs ids next).lookup a = some t)
    (hb : (assignIDs ids next).lookup b = some t) :
    a = b :=
  assignIDs_target_unique (lookup_mem ha) (lookup_mem hb)

/-- Every fresh target lies strictly above the relocation floor, so no
rewritten label can collide with the existing instruction stream. -/
theorem assignIDs_fresh {id t : Int} {ids : List Int} {start : Int}
    (h : (assignIDs ids start).lookup id = some t) :
    start ≤ t ∧ t < start + ids.length :=
  assignIDs_target_bounds (lookup_mem h)

/-- `KIRLabelRelocation.rewriteLabels`: apply the mapping to one instruction.
Marker operands are decoded, remapped, and re-encoded; targets absent from
the mapping pass through unchanged. -/
def rewriteRow (mapping : List (Int × Int)) (row : Row) : Row :=
  match row.kind with
  | .labelDef | .plainTarget =>
    { row with target := (mapping.lookup row.target).getD row.target }
  | .jump =>
    match labelFor row.target with
    | some external =>
      { row with target := markerFor ((mapping.lookup external).getD external) }
    | none =>
      { row with target := (mapping.lookup row.target).getD row.target }

/-- `KIRLabelRelocation.relocatingLabels(of:existingMaxLabelID:)`. Relocation
triggers exactly when the stream's smallest label id would collide with the
existing stream; otherwise the rows pass through unchanged. -/
def relocate (rows : List Row) (existingMax : Option Int) : List Row :=
  match existingMax with
  | none => rows
  | some m =>
    match collectIDs rows with
    | [] => rows
    | lowest :: rest =>
      if lowest ≤ m then
        rows.map (rewriteRow (assignIDs (lowest :: rest) (m + 1)))
      else rows

theorem relocate_length (rows : List Row) (existingMax : Option Int) :
    (relocate rows existingMax).length = rows.length := by
  cases existingMax <;> grind [relocate]

theorem relocate_eq_self_of_none (rows : List Row) :
    relocate rows none = rows := rfl

theorem relocate_eq_self_of_empty (rows : List Row) (m : Int)
    (h : collectIDs rows = []) :
    relocate rows (some m) = rows := by
  grind [relocate]

theorem relocate_eq_self_of_above (rows : List Row) (m lowest : Int) (rest : List Int)
    (h : collectIDs rows = lowest :: rest) (above : m < lowest) :
    relocate rows (some m) = rows := by
  grind [relocate]

/-- Domain characterization: an id enters the relocation set only because
some instruction references it as a plain target or definition, or because
it is the locally defined target of a jump marker. -/
theorem mem_collectIDs_cases {id : Int} {rows : List Row}
    (h : id ∈ collectIDs rows) :
    (∃ row ∈ rows, maxTargetOf row = some id) ∨ id ∈ locallyDefined rows := by
  rw [mem_collectIDs] at h
  obtain ⟨⟨k, t⟩, hrow, hid⟩ := List.mem_flatMap.mp h
  cases k <;> grind [rowIDs, maxTargetOf]

/-- Coverage in the other direction: every locally defined label is part of
the relocation set, so definitions and their references are relocated
together. -/
theorem mem_collectIDs_of_labelDef {row : Row} {rows : List Row}
    (hrow : row ∈ rows) (hk : row.kind = .labelDef) :
    row.target ∈ collectIDs rows := by
  rw [mem_collectIDs]
  apply List.mem_flatMap.mpr
  exact ⟨row, hrow, by simp [rowIDs, hk]⟩

/-- A jump target that is defined nowhere in the stream and never referenced
as a plain target or definition does not enter the relocation set, so its
marker encoding passes through the rewrite unchanged. -/
theorem not_mem_collectIDs_of_external {rows : List Row} {target : Int}
    (hnot : target ∉ locallyDefined rows)
    (hnoplain : ∀ row ∈ rows, maxTargetOf row ≠ some target) :
    target ∉ collectIDs rows := by
  intro hin
  rcases mem_collectIDs_cases hin with ⟨row, hrow, hmax⟩ | hdefined
  · exact hnoplain row hrow hmax
  · exact hnot hdefined

/-- Shared labels stay shared: the rewrite is a pure function of the row,
so two rows with the same kind and target rewrite to the same result. -/
theorem rewriteRow_congruent (mapping : List (Int × Int)) (row other : Row)
    (h : row = other) : rewriteRow mapping row = rewriteRow mapping other :=
  congrArg (rewriteRow mapping) h

end ParserProofs.KIRLabelRelocation
