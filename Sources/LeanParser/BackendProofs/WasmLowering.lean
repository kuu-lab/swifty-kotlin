import Init
import Std.Data.HashSet
import ParserProofs.FrontendControlFlow
import Std.Data.HashMap.Basic
import Std.Data.HashSet.Basic

set_option warningAsError true

namespace ParserProofs.WasmBoxUnbox

abbrev WBUBytes := List UInt8

inductive WBUNameFamily where
  | none
  | box
  | unbox
deriving DecidableEq, Repr

private def wbuASCII (text : String) : WBUBytes := text.toUTF8.data.toList

def wbuBoxPrefix : WBUBytes := [107, 107, 95, 98, 111, 120, 95]
def wbuUnboxPrefix : WBUBytes := [107, 107, 95, 117, 110, 98, 111, 120, 95]

def wbuHasPrefix : WBUBytes → WBUBytes → Bool := List.isPrefixOf

def wbuFamily (name : WBUBytes) : WBUNameFamily :=
  if wbuHasPrefix wbuBoxPrefix name then
    .box
  else if wbuHasPrefix wbuUnboxPrefix name then
    .unbox
  else
    .none

def wbuIsBoxName (name : WBUBytes) : Bool := wbuFamily name == .box
def wbuIsUnboxName (name : WBUBytes) : Bool := wbuFamily name == .unbox

private def kkBoxDouble : WBUBytes := wbuASCII "kk_box_double"
private def kkBoxDoubleStatic : WBUBytes := wbuASCII "kk_box_double_static"
private def kkBoxDoubleNonnull : WBUBytes := wbuASCII "kk_box_double_nonnull"
private def kkBoxDoubleNonnullStatic : WBUBytes := wbuASCII "kk_box_double_nonnull_static"
private def kkBoxLongNonnull : WBUBytes := wbuASCII "kk_box_long_nonnull"
private def kkBoxLongNonnullStatic : WBUBytes := wbuASCII "kk_box_long_nonnull_static"
private def kkBoxULongNonnull : WBUBytes := wbuASCII "kk_box_ulong_nonnull"
private def kkBoxULongNonnullStatic : WBUBytes := wbuASCII "kk_box_ulong_nonnull_static"
private def kkBoxFloat : WBUBytes := wbuASCII "kk_box_float"
private def kkBoxFloatStatic : WBUBytes := wbuASCII "kk_box_float_static"

private def kkUnboxDouble : WBUBytes := wbuASCII "kk_unbox_double"
private def kkUnboxDoubleStatic : WBUBytes := wbuASCII "kk_unbox_double_static"
private def kkUnboxDoubleNonnull : WBUBytes := wbuASCII "kk_unbox_double_nonnull"
private def kkUnboxDoubleNonnullStatic : WBUBytes := wbuASCII "kk_unbox_double_nonnull_static"
private def kkUnboxLong : WBUBytes := wbuASCII "kk_unbox_long"
private def kkUnboxLongStatic : WBUBytes := wbuASCII "kk_unbox_long_static"
private def kkUnboxLongNonnull : WBUBytes := wbuASCII "kk_unbox_long_nonnull"
private def kkUnboxLongNonnullStatic : WBUBytes := wbuASCII "kk_unbox_long_nonnull_static"
private def kkUnboxULong : WBUBytes := wbuASCII "kk_unbox_ulong"
private def kkUnboxULongStatic : WBUBytes := wbuASCII "kk_unbox_ulong_static"
private def kkUnboxULongNonnull : WBUBytes := wbuASCII "kk_unbox_ulong_nonnull"
private def kkUnboxULongNonnullStatic : WBUBytes := wbuASCII "kk_unbox_ulong_nonnull_static"
private def kkUnboxFloat : WBUBytes := wbuASCII "kk_unbox_float"
private def kkUnboxFloatStatic : WBUBytes := wbuASCII "kk_unbox_float_static"

private def wasmBoxDoubleNullable : WBUBytes := wbuASCII "__kk_wasm_box_double_nullable"
private def wasmBoxDouble : WBUBytes := wbuASCII "__kk_wasm_box_double"
private def wasmBoxLong : WBUBytes := wbuASCII "__kk_wasm_box_long"
private def wasmBoxULong : WBUBytes := wbuASCII "__kk_wasm_box_ulong"
private def wasmBoxFloat : WBUBytes := wbuASCII "__kk_wasm_box_float"
private def wasmUnboxDouble : WBUBytes := wbuASCII "__kk_wasm_unbox_double"
private def wasmUnboxLong : WBUBytes := wbuASCII "__kk_wasm_unbox_long"
private def wasmUnboxULong : WBUBytes := wbuASCII "__kk_wasm_unbox_ulong"
private def wasmUnboxFloat : WBUBytes := wbuASCII "__kk_wasm_unbox_float"

def wbuBoxHelper (name : WBUBytes) : Option WBUBytes :=
  if name == kkBoxDouble || name == kkBoxDoubleStatic then
    some wasmBoxDoubleNullable
  else if name == kkBoxDoubleNonnull then
    some wasmBoxDouble
  else if name == kkBoxDoubleNonnullStatic then
    some (wbuASCII "__kk_wasm_box_double_raw")
  else if name == kkBoxLongNonnull then
    some wasmBoxLong
  else if name == kkBoxLongNonnullStatic then
    some (wbuASCII "__kk_wasm_box_long_raw")
  else if name == kkBoxULongNonnull then
    some wasmBoxULong
  else if name == kkBoxULongNonnullStatic then
    some (wbuASCII "__kk_wasm_box_ulong_raw")
  else if name == kkBoxFloat then
    some wasmBoxFloat
  else if name == kkBoxFloatStatic then
    some (wbuASCII "__kk_wasm_box_float_raw")
  else if name == wbuASCII "kk_box_int" || name == wbuASCII "kk_box_int_static" then
    some (wbuASCII "__kk_wasm_box_int")
  else if name == wbuASCII "kk_box_bool" || name == wbuASCII "kk_box_bool_static" then
    some (wbuASCII "__kk_wasm_box_bool")
  else if name == wbuASCII "kk_box_char" || name == wbuASCII "kk_box_char_static" then
    some (wbuASCII "__kk_wasm_box_char")
  else if name == wbuASCII "kk_box_unit" then
    some (wbuASCII "__kk_wasm_box_unit")
  else if name == wbuASCII "kk_box_long" || name == wbuASCII "kk_box_long_static" then
    some (wbuASCII "__kk_wasm_box_long_nullable")
  else if name == wbuASCII "kk_box_ulong" || name == wbuASCII "kk_box_ulong_static" then
    some (wbuASCII "__kk_wasm_box_ulong_nullable")
  else if name == wbuASCII "kk_box_byte" || name == wbuASCII "kk_box_byte_static" then
    some (wbuASCII "__kk_wasm_box_byte")
  else if name == wbuASCII "kk_box_short" || name == wbuASCII "kk_box_short_static" then
    some (wbuASCII "__kk_wasm_box_short")
  else if name == wbuASCII "kk_box_uint" || name == wbuASCII "kk_box_uint_static" then
    some (wbuASCII "__kk_wasm_box_uint")
  else if name == wbuASCII "kk_box_ubyte" || name == wbuASCII "kk_box_ubyte_static" then
    some (wbuASCII "__kk_wasm_box_ubyte")
  else if name == wbuASCII "kk_box_ushort" || name == wbuASCII "kk_box_ushort_static" then
    some (wbuASCII "__kk_wasm_box_ushort")
  else
    none

def wbuUnboxHelper (name : WBUBytes) : Option WBUBytes :=
  if name == kkUnboxDouble || name == kkUnboxDoubleStatic ||
      name == kkUnboxDoubleNonnull || name == kkUnboxDoubleNonnullStatic then
    some wasmUnboxDouble
  else if name == kkUnboxLong || name == kkUnboxLongStatic ||
      name == kkUnboxLongNonnull || name == kkUnboxLongNonnullStatic then
    some wasmUnboxLong
  else if name == kkUnboxULong || name == kkUnboxULongStatic ||
      name == kkUnboxULongNonnull || name == kkUnboxULongNonnullStatic then
    some wasmUnboxULong
  else if name == kkUnboxFloat || name == kkUnboxFloatStatic then
    some wasmUnboxFloat
  else if name == wbuASCII "kk_unbox_bool" || name == wbuASCII "kk_unbox_bool_static" then
    some (wbuASCII "__kk_wasm_unbox_bool")
  else if name == wbuASCII "kk_unbox_char" || name == wbuASCII "kk_unbox_char_static" then
    some (wbuASCII "__kk_wasm_unbox_char")
  else if name == wbuASCII "kk_unbox_int" || name == wbuASCII "kk_unbox_int_static" then
    some (wbuASCII "__kk_wasm_unbox_int")
  else
    none

def wbuHelperFor (family : WBUNameFamily) (name : WBUBytes) : Option WBUBytes :=
  match family with
  | .box => wbuBoxHelper name
  | .unbox => wbuUnboxHelper name
  | .none => none

theorem wbuHasPrefix_self_append (pfx suffix : WBUBytes) :
    wbuHasPrefix pfx (pfx ++ suffix) = true :=
  List.isPrefixOf_iff_prefix.mpr (List.prefix_append pfx suffix)

theorem box_prefix_extension_is_box_family (suffix : WBUBytes) :
    wbuFamily (wbuBoxPrefix ++ suffix) = .box := by
  simp [wbuFamily, wbuHasPrefix_self_append]

theorem box_prefix_is_not_unbox_prefix_extension (suffix : WBUBytes) :
    wbuHasPrefix wbuBoxPrefix (wbuUnboxPrefix ++ suffix) = false := by
  simp [wbuHasPrefix, List.isPrefixOf, wbuBoxPrefix, wbuUnboxPrefix]

theorem unbox_prefix_extension_is_unbox_family (suffix : WBUBytes) :
    wbuFamily (wbuUnboxPrefix ++ suffix) = .unbox := by
  simp [wbuFamily, wbuHasPrefix_self_append, box_prefix_is_not_unbox_prefix_extension]

theorem families_are_disjoint (name : WBUBytes) :
    (wbuIsBoxName name && wbuIsUnboxName name) = false := by
  unfold wbuIsBoxName wbuIsUnboxName
  cases wbuFamily name <;> rfl

theorem nonfamily_name_has_no_helper (name : WBUBytes)
    (classification : wbuFamily name = .none) :
    wbuHelperFor (wbuFamily name) name = none := by
  simp [classification, wbuHelperFor]

theorem unknown_box_name_has_box_family_but_no_helper :
    wbuFamily (wbuASCII "kk_box_unknown") = .box ∧
      wbuHelperFor (wbuFamily (wbuASCII "kk_box_unknown")) (wbuASCII "kk_box_unknown") = none := by
  decide

theorem unknown_unbox_name_has_unbox_family_but_no_helper :
    wbuFamily (wbuASCII "kk_unbox_unknown") = .unbox ∧
      wbuHelperFor (wbuFamily (wbuASCII "kk_unbox_unknown")) (wbuASCII "kk_unbox_unknown") = none := by
  decide

theorem boundary_names_keep_prefix_classification :
    wbuFamily (wbuASCII "kk_box") = .none ∧
      wbuFamily (wbuASCII "kk_box_") = .box ∧
      wbuFamily (wbuASCII "kk_unbox") = .none ∧
      wbuFamily (wbuASCII "kk_unbox_") = .unbox ∧
      wbuFamily [] = .none := by
  decide

theorem exact_box_helper_selection :
    wbuBoxHelper kkBoxDouble = some wasmBoxDoubleNullable ∧
      wbuBoxHelper kkBoxDoubleStatic = some wasmBoxDoubleNullable ∧
      wbuBoxHelper kkBoxDoubleNonnull = some wasmBoxDouble ∧
      wbuBoxHelper kkBoxDoubleNonnullStatic = some (wbuASCII "__kk_wasm_box_double_raw") ∧
      wbuBoxHelper kkBoxLongNonnull = some wasmBoxLong ∧
      wbuBoxHelper kkBoxLongNonnullStatic = some (wbuASCII "__kk_wasm_box_long_raw") ∧
      wbuBoxHelper kkBoxULongNonnull = some wasmBoxULong ∧
      wbuBoxHelper kkBoxULongNonnullStatic = some (wbuASCII "__kk_wasm_box_ulong_raw") ∧
      wbuBoxHelper kkBoxFloat = some wasmBoxFloat ∧
      wbuBoxHelper kkBoxFloatStatic = some (wbuASCII "__kk_wasm_box_float_raw") := by
  decide

theorem exact_unbox_helper_selection :
    wbuUnboxHelper kkUnboxDouble = some wasmUnboxDouble ∧
      wbuUnboxHelper kkUnboxDoubleStatic = some wasmUnboxDouble ∧
      wbuUnboxHelper kkUnboxDoubleNonnull = some wasmUnboxDouble ∧
      wbuUnboxHelper kkUnboxDoubleNonnullStatic = some wasmUnboxDouble ∧
      wbuUnboxHelper kkUnboxLong = some wasmUnboxLong ∧
      wbuUnboxHelper kkUnboxLongStatic = some wasmUnboxLong ∧
      wbuUnboxHelper kkUnboxLongNonnull = some wasmUnboxLong ∧
      wbuUnboxHelper kkUnboxLongNonnullStatic = some wasmUnboxLong ∧
      wbuUnboxHelper kkUnboxULong = some wasmUnboxULong ∧
      wbuUnboxHelper kkUnboxULongStatic = some wasmUnboxULong ∧
      wbuUnboxHelper kkUnboxULongNonnull = some wasmUnboxULong ∧
      wbuUnboxHelper kkUnboxULongNonnullStatic = some wasmUnboxULong ∧
      wbuUnboxHelper kkUnboxFloat = some wasmUnboxFloat ∧
      wbuUnboxHelper kkUnboxFloatStatic = some wasmUnboxFloat := by
  decide

theorem erased_scalar_helpers_preserve_box_kinds :
    wbuBoxHelper (wbuASCII "kk_box_int") = some (wbuASCII "__kk_wasm_box_int") ∧
      wbuBoxHelper (wbuASCII "kk_box_int_static") = some (wbuASCII "__kk_wasm_box_int") ∧
      wbuBoxHelper (wbuASCII "kk_box_bool") = some (wbuASCII "__kk_wasm_box_bool") ∧
      wbuBoxHelper (wbuASCII "kk_box_bool_static") = some (wbuASCII "__kk_wasm_box_bool") ∧
      wbuUnboxHelper (wbuASCII "kk_unbox_bool") = some (wbuASCII "__kk_wasm_unbox_bool") ∧
      wbuUnboxHelper (wbuASCII "kk_unbox_bool_static") = some (wbuASCII "__kk_wasm_unbox_bool") ∧
      wbuBoxHelper (wbuASCII "kk_box_char") = some (wbuASCII "__kk_wasm_box_char") ∧
      wbuBoxHelper (wbuASCII "kk_box_char_static") = some (wbuASCII "__kk_wasm_box_char") ∧
      wbuUnboxHelper (wbuASCII "kk_unbox_char") = some (wbuASCII "__kk_wasm_unbox_char") ∧
      wbuUnboxHelper (wbuASCII "kk_unbox_char_static") = some (wbuASCII "__kk_wasm_unbox_char") ∧
      wbuBoxHelper (wbuASCII "kk_box_unit") = some (wbuASCII "__kk_wasm_box_unit") ∧
      wbuBoxHelper (wbuASCII "kk_box_long") = some (wbuASCII "__kk_wasm_box_long_nullable") ∧
      wbuBoxHelper (wbuASCII "kk_box_long_static") = some (wbuASCII "__kk_wasm_box_long_nullable") ∧
      wbuBoxHelper (wbuASCII "kk_box_ulong") = some (wbuASCII "__kk_wasm_box_ulong_nullable") ∧
      wbuBoxHelper (wbuASCII "kk_box_ulong_static") = some (wbuASCII "__kk_wasm_box_ulong_nullable") := by
  decide

theorem narrow_integer_helpers_preserve_box_kinds :
    wbuBoxHelper (wbuASCII "kk_box_byte") = some (wbuASCII "__kk_wasm_box_byte") ∧
      wbuBoxHelper (wbuASCII "kk_box_byte_static") = some (wbuASCII "__kk_wasm_box_byte") ∧
      wbuBoxHelper (wbuASCII "kk_box_short") = some (wbuASCII "__kk_wasm_box_short") ∧
      wbuBoxHelper (wbuASCII "kk_box_short_static") = some (wbuASCII "__kk_wasm_box_short") ∧
      wbuBoxHelper (wbuASCII "kk_box_uint") = some (wbuASCII "__kk_wasm_box_uint") ∧
      wbuBoxHelper (wbuASCII "kk_box_uint_static") = some (wbuASCII "__kk_wasm_box_uint") ∧
      wbuBoxHelper (wbuASCII "kk_box_ubyte") = some (wbuASCII "__kk_wasm_box_ubyte") ∧
      wbuBoxHelper (wbuASCII "kk_box_ubyte_static") = some (wbuASCII "__kk_wasm_box_ubyte") ∧
      wbuBoxHelper (wbuASCII "kk_box_ushort") = some (wbuASCII "__kk_wasm_box_ushort") ∧
      wbuBoxHelper (wbuASCII "kk_box_ushort_static") = some (wbuASCII "__kk_wasm_box_ushort") ∧
      wbuUnboxHelper (wbuASCII "kk_unbox_int") = some (wbuASCII "__kk_wasm_unbox_int") ∧
      wbuUnboxHelper (wbuASCII "kk_unbox_int_static") = some (wbuASCII "__kk_wasm_unbox_int") ∧
      wbuBoxHelper (wbuASCII "kk_box_byte_extra") = none := by
  decide

theorem embedded_and_unicode_names_keep_exact_prefix_and_helper_rules :
    wbuFamily (wbuASCII "xkk_box_double") = .none ∧
      wbuFamily (wbuASCII "kk_boxé_double") = .none ∧
      wbuFamily (wbuASCII "kk_box_doubleé") = .box ∧
      wbuHelperFor (wbuFamily (wbuASCII "kk_box_doubleé")) (wbuASCII "kk_box_doubleé") = none := by
  decide

end ParserProofs.WasmBoxUnbox

namespace ParserProofs.WasmControlFlowIntervals

structure LabelPosition where
  label : UInt32
  position : Nat

structure BranchEdge where
  target : UInt32
  source : Nat

structure Interval where
  label : UInt32
  openAt : Nat
  closeAt : Nat
  isLoop : Bool
  deriving DecidableEq

private def branchExtent (edges : List BranchEdge) (label : UInt32) : Option (Nat × Nat) :=
  edges.foldl (fun extent edge =>
    if edge.target == label then
      let (first, last) := extent.getD (edge.source, edge.source)
      some (min first edge.source, max last edge.source)
    else
      extent) none

private def seed (label : LabelPosition) (first last : Nat) : Option Interval :=
  if last > label.position then
    if first < label.position then none
    else some ⟨label.label, label.position, last + 1, true⟩
  else if first < label.position then
    some ⟨label.label, first, label.position, false⟩
  else
    none

private def seedLabel (edges : List BranchEdge) (label : LabelPosition) : Option (Option Interval) :=
  match branchExtent edges label.label with
  | none => some none
  | some (first, last) => (seed label first last).map some

/-- The caller supplies one position per label, using the first KIR definition. -/
private def seedIntervals (labels : List LabelPosition) (edges : List BranchEdge) : Option (List Interval) :=
  labels.filterMapM (seedLabel edges)

-- Only a forward block may widen across the open of a crossing interval.
private def widen (other current : Interval) : Interval :=
  if !current.isLoop && decide (other.openAt < current.openAt ∧
      current.openAt < other.closeAt ∧ other.closeAt < current.closeAt) then
    { current with openAt := other.openAt }
  else
    current

private def widenAcross (others : List Interval) (current : Interval) : Interval :=
  others.foldl (fun interval other => widen other interval) current

private def totalOpen (intervals : List Interval) : Nat :=
  (intervals.map Interval.openAt).sum

private theorem widen_monotone (other current : Interval) :
    (widen other current).openAt ≤ current.openAt ∧
      ((widen other current).openAt = current.openAt → widen other current = current) := by
  unfold widen
  split
  · rename_i crosses
    simp only [Bool.and_eq_true, decide_eq_true_eq] at crosses
    exact ⟨Nat.le_of_lt crosses.2.1, fun equal => (Nat.ne_of_lt crosses.2.1 equal).elim⟩
  · simp

private theorem widenAcross_monotone (others : List Interval) (current : Interval) :
    (widenAcross others current).openAt ≤ current.openAt ∧
      ((widenAcross others current).openAt = current.openAt → widenAcross others current = current) := by
  induction others generalizing current with
  | nil => simp [widenAcross]
  | cons other rest ih =>
    change (widenAcross rest (widen other current)).openAt ≤ current.openAt ∧ _
    have step := widen_monotone other current
    have tail := ih (widen other current)
    refine ⟨Nat.le_trans tail.1 step.1, ?_⟩
    intro equal
    change (widenAcross rest (widen other current)).openAt = current.openAt at equal
    change widenAcross rest (widen other current) = current
    rw [tail.2 (by omega), step.2 (by omega)]

private theorem pass_monotone (others intervals : List Interval) :
    totalOpen (intervals.map (widenAcross others)) ≤ totalOpen intervals ∧
      (totalOpen (intervals.map (widenAcross others)) = totalOpen intervals →
        intervals.map (widenAcross others) = intervals) := by
  induction intervals with
  | nil => simp
  | cons interval rest ih =>
    have step := widenAcross_monotone others interval
    simp only [List.map_cons, totalOpen, List.sum_cons] at *
    refine ⟨by omega, fun equal => ?_⟩
    rw [step.2 (by omega), ih.2 (by omega)]

private def widenPass (intervals : List Interval) : List Interval :=
  intervals.map (widenAcross intervals)

-- Each changing pass strictly decreases the sum of the opening positions.
private def normalize (intervals : List Interval) : List Interval :=
  let next := widenPass intervals
  if next = intervals then intervals else normalize next
termination_by totalOpen intervals
decreasing_by
  have stable := pass_monotone intervals intervals
  change totalOpen (widenPass intervals) < totalOpen intervals
  apply Nat.lt_of_le_of_ne stable.1
  exact fun equal => ‹next ≠ intervals› (stable.2 equal)

private def loops (intervals : List Interval) : List Interval :=
  intervals.filter Interval.isLoop

private theorem widenAcross_preserves_kind (others : List Interval) (interval : Interval) :
    (widenAcross others interval).isLoop = interval.isLoop := by
  induction others generalizing interval with
  | nil => rfl
  | cons other rest ih =>
    change (widenAcross rest (widen other interval)).isLoop = _
    rw [ih]
    unfold widen
    split <;> rfl

private theorem widenAcross_loop (others : List Interval) (interval : Interval)
    (h : interval.isLoop = true) : widenAcross others interval = interval := by
  induction others generalizing interval with
  | nil => rfl
  | cons other rest ih =>
    change widenAcross rest (widen other interval) = _
    simp [widen, h, ih interval h]

private theorem loops_pass (others intervals : List Interval) :
    loops (intervals.map (widenAcross others)) = loops intervals := by
  induction intervals with
  | nil => rfl
  | cons interval rest ih =>
    simp only [List.map_cons, loops, List.filter_cons, widenAcross_preserves_kind] at *
    cases h : interval.isLoop <;> simp [h, ih, widenAcross_loop others interval]

private theorem normalize_preserves_loops (intervals : List Interval) :
    loops (normalize intervals) = loops intervals := by
  rw [normalize]
  split
  · rfl
  · rw [normalize_preserves_loops, widenPass, loops_pass]
termination_by totalOpen intervals
decreasing_by
  have stable := pass_monotone intervals intervals
  apply Nat.lt_of_le_of_ne stable.1
  exact fun equal => ‹widenPass intervals ≠ intervals› (stable.2 equal)

/-- Half-open intervals may be disjoint (including touching) or contain one another. -/
def NestedOrDisjoint (a b : Interval) : Prop :=
  a.closeAt ≤ b.openAt ∨ b.closeAt ≤ a.openAt ∨
    (a.openAt ≤ b.openAt ∧ b.closeAt ≤ a.closeAt) ∨
    (b.openAt ≤ a.openAt ∧ a.closeAt ≤ b.closeAt)

instance (a b : Interval) : Decidable (NestedOrDisjoint a b) :=
  inferInstanceAs (Decidable (_ ∨ _ ∨ _ ∨ _))

def plan (labels : List LabelPosition) (edges : List BranchEdge) : Option (List Interval) := do
  let intervals := normalize (← seedIntervals labels edges)
  if intervals.Pairwise NestedOrDisjoint then some intervals else none

private theorem accepted_plan {labels edges intervals} (accepted : plan labels edges = some intervals) :
    ∃ initial, seedIntervals labels edges = some initial ∧ normalize initial = intervals ∧
      intervals.Pairwise NestedOrDisjoint := by
  cases h : seedIntervals labels edges <;> grind [plan]

theorem accepted_intervals_are_nested {labels edges intervals}
    (accepted : plan labels edges = some intervals) : intervals.Pairwise NestedOrDisjoint := by
  obtain ⟨_, _, _, nested⟩ := accepted_plan accepted
  exact nested

private theorem seed_loop_origin {label first last interval}
    (seeded : seed label first last = some interval) (loop : interval.isLoop = true) :
    label.label = interval.label ∧ label.position = interval.openAt := by
  grind [seed]

private theorem seeded_loop_origin {labels edges intervals interval}
    (seeded : seedIntervals labels edges = some intervals)
    (member : interval ∈ intervals) (loop : interval.isLoop = true) :
    ∃ label ∈ labels, label.label = interval.label ∧ label.position = interval.openAt := by
  induction labels generalizing intervals with
  | nil =>
    simp [seedIntervals] at seeded
    subst intervals
    simp at member
  | cons label rest ih =>
    unfold seedIntervals at seeded
    rw [List.filterMapM_cons] at seeded
    unfold seedLabel at seeded
    split at seeded
    · change seedIntervals rest edges = some intervals at seeded
      obtain ⟨origin, mem, atHeader⟩ := ih seeded member
      exact ⟨origin, List.mem_cons_of_mem _ mem, atHeader⟩
    · rename_i first last _
      cases head : seed label first last with
      | none => simp [head, bind] at seeded
      | some candidate =>
        rw [head] at seeded
        change (do
          let remaining ← seedIntervals rest edges
          pure (candidate :: remaining)) = some intervals at seeded
        cases tail : seedIntervals rest edges with
        | none => simp [tail, bind] at seeded
        | some remaining =>
          simp [tail, bind, pure] at seeded
          subst intervals
          rcases List.mem_cons.1 member with equal | inTail
          · subst interval
            exact ⟨label, List.mem_cons_self, seed_loop_origin head loop⟩
          · obtain ⟨origin, mem, atHeader⟩ := ih tail inTail
            exact ⟨origin, List.mem_cons_of_mem _ mem, atHeader⟩

theorem accepted_loop_starts_at_label {labels edges intervals interval}
    (accepted : plan labels edges = some intervals)
    (member : interval ∈ intervals) (loop : interval.isLoop = true) :
    ∃ label ∈ labels, label.label = interval.label ∧ label.position = interval.openAt := by
  obtain ⟨initial, seeded, normalized, _⟩ := accepted_plan accepted
  subst intervals
  have inLoops : interval ∈ loops (normalize initial) := List.mem_filter.2 ⟨member, loop⟩
  rw [normalize_preserves_loops] at inLoops
  exact seeded_loop_origin seeded (List.mem_filter.1 inLoops).1 loop

end ParserProofs.WasmControlFlowIntervals

namespace ParserProofs.WasmDispatcherBlocks

open ControlFlowBlocks

structure Plan where
  blocks : Array (Nat × Nat)
  labels : Array (Nat × Nat)

private def closeBlock (blocks : Array (Nat × Nat)) (start stop : Nat) :
    Array (Nat × Nat) :=
  if start < stop then blocks.push (start, stop) else blocks

def plan (instructions : Array FlowInstruction) : Plan := Id.run do
  let mut blocks := #[]
  let mut labels := #[]
  let mut seen : Std.HashSet Nat := {}
  let mut start := 0
  let mut previous := FlowKind.terminal
  let mut index := 0
  for instruction in instructions do
    if isLeader previous instruction.kind then
      blocks := closeBlock blocks start index
      start := index
    if startsBlock instruction.kind && !seen.contains instruction.target then
      labels := labels.push (instruction.target, blocks.size)
      seen := seen.insert instruction.target
    previous := instruction.kind
    index := index + 1
  return ⟨closeBlock blocks start instructions.size, labels⟩

theorem closeBlock_final_end (blocks : Array (Nat × Nat)) {start stop : Nat}
    (nonempty : start < stop) :
    (closeBlock blocks start stop).back? = some (start, stop) := by
  simp [closeBlock, nonempty]

end ParserProofs.WasmDispatcherBlocks

namespace ParserProofs.WasmFunctionName

inductive Query where
  | namespaceSeparator
  | syntheticIDSuffix
  | numberSuffix
  | syntheticPrefix

def demangledEnd (find : Query → UInt64 → Option UInt64) (endOffset : UInt64) : UInt64 :=
  let nameEnd := (find .namespaceSeparator endOffset).getD endOffset
  match find .syntheticIDSuffix nameEnd with
  | some start => start
  | none =>
    if (find .syntheticPrefix nameEnd).isSome then nameEnd
    else (find .numberSuffix nameEnd).getD nameEnd

theorem syntheticIDPreservesNumericNameTail
    (find : Query → UInt64 → Option UInt64) (endOffset nameEnd start : UInt64)
    (namespaceEnd : (find .namespaceSeparator endOffset).getD endOffset = nameEnd)
    (syntheticID : find .syntheticIDSuffix nameEnd = some start) :
    demangledEnd find endOffset = start := by
  simp [demangledEnd, namespaceEnd, syntheticID]

theorem syntheticNameKeepsNumericSuffix
    (find : Query → UInt64 → Option UInt64) (endOffset nameEnd : UInt64)
    (namespaceEnd : (find .namespaceSeparator endOffset).getD endOffset = nameEnd)
    (noSyntheticID : find .syntheticIDSuffix nameEnd = none)
    (syntheticPrefix : (find .syntheticPrefix nameEnd).isSome = true) :
    demangledEnd find endOffset = nameEnd := by
  simp [demangledEnd, namespaceEnd, noSyntheticID, syntheticPrefix]

theorem regularNameUsesNumericSuffixWithinNamespaceBoundary
    (find : Query → UInt64 → Option UInt64) (endOffset nameEnd : UInt64)
    (namespaceEnd : find .namespaceSeparator endOffset = some nameEnd)
    (noSyntheticID : find .syntheticIDSuffix nameEnd = none)
    (noSyntheticPrefix : find .syntheticPrefix nameEnd = none) :
    demangledEnd find endOffset = (find .numberSuffix nameEnd).getD nameEnd := by
  simp [demangledEnd, namespaceEnd, noSyntheticID, noSyntheticPrefix]

end ParserProofs.WasmFunctionName

namespace ParserProofs.WasmLocalSlots

structure WLSpan where
  first : Nat
  last : Nat
  deriving DecidableEq, Inhabited

structure WLInterval where
  id : Nat
  start : Nat
  finish : Nat
  deriving DecidableEq, Inhabited

structure WLInput where
  paramCount : Nat
  bodyCount : Nat
  reuse : Bool
  defs : List (Nat × Nat)
  uses : List (Nat × Nat)
  boundaries : List Nat
  loops : List (Nat × Nat)

structure WLResult where
  assignments : List (Nat × Nat)
  scratchLocal : Nat
  nextLocal : Nat
  deriving DecidableEq

private abbrev WLSpanMap := Std.HashMap Nat WLSpan
private abbrev WLIdSet := Std.HashSet Nat

private def wlRecordSpan (spans : WLSpanMap) (id pos : Nat) : WLSpanMap :=
  match spans.get? id with
  | some span => spans.insert id ⟨min span.first pos, max span.last pos⟩
  | none => spans.insert id ⟨pos, pos⟩

private def wlScanDefs (events : List (Nat × Nat)) : WLSpanMap × List Nat :=
  let step := fun (state : WLSpanMap × WLIdSet × List Nat) (event : Nat × Nat) =>
    let (spans, seen, reversed) := state
    let (id, pos) := event
    let nextSpans := wlRecordSpan spans id pos
    if seen.contains id then
      (nextSpans, seen, reversed)
    else
      (nextSpans, seen.insert id, id :: reversed)
  let (spans, _, reversed) := events.foldl step ({}, {}, [])
  (spans, reversed.reverse)

private def wlScanUses (events : List (Nat × Nat)) : WLSpanMap :=
  events.foldl (fun spans event => wlRecordSpan spans event.1 event.2) {}

private def wlBoundaryInRange (boundaries : List Nat) (start finish : Nat) : Bool :=
  boundaries.any fun pos => start <= pos && pos <= finish

private def wlExtendInterval
    (uses : WLSpanMap) (boundaries : List Nat) (loops : List (Nat × Nat))
    (bodyCount : Nat) (id : Nat) (defSpan : WLSpan) : WLInterval :=
  let useSpan := uses.get? id
  let initialStart := match useSpan with
    | some span => min span.first defSpan.first
    | none => defSpan.first
  let initialFinish := match useSpan with
    | some span => max span.last defSpan.last
    | none => defSpan.last
  let useBeforeDef := match useSpan with
    | some span => span.first < defSpan.first
    | none => false
  let crossesBoundary := wlBoundaryInRange boundaries initialStart initialFinish
  let step := fun (state : Nat × Nat × Bool) (loop : Nat × Nat) =>
    let (start, finish, _) := state
    let (openPos, closePos) := loop
    if start <= closePos && finish >= openPos then
      if start < openPos || useBeforeDef || crossesBoundary then
        (min start openPos, max finish closePos, true)
      else
        (start, finish, true)
    else
      state
  let (loopStart, loopFinish, coveredByLoop) := loops.foldl step (initialStart, initialFinish, false)
  if useBeforeDef && !coveredByLoop then
    ⟨id, 0, bodyCount⟩
  else
    ⟨id, loopStart, loopFinish⟩

private def wlIntervals (input : WLInput) (defs : WLSpanMap) (uses : WLSpanMap) (ordered : List Nat) : List WLInterval :=
  ordered.map fun id =>
    wlExtendInterval uses input.boundaries input.loops input.bodyCount id (defs.getD id ⟨0, 0⟩)

private def wlStartsAt (bodyCount : Nat) (intervals : List WLInterval) : Array (List WLInterval) :=
  let empty := Array.replicate (bodyCount + 1) []
  let reversed := intervals.foldl (fun rows interval => rows.modify interval.start (interval :: ·)) empty
  reversed.map List.reverse

private structure WLAllocState where
  assignments : List (Nat × Nat)
  expireAt : Array (Array Nat)
  free : List Nat
  nextLocal : Nat

private def wlAllocateReuse (bodyCount paramCount : Nat) (startsAt : Array (List WLInterval)) : WLAllocState := Id.run do
  let mut state : WLAllocState := {
    assignments := []
    expireAt := Array.replicate (bodyCount + 1) #[]
    free := []
    nextLocal := paramCount
  }
  for pos in [:bodyCount + 1] do
    for interval in startsAt[pos]! do
      let (slot, free, nextLocal) := match state.free with
        | reused :: rest => (reused, rest, state.nextLocal)
        | [] => (state.nextLocal, [], state.nextLocal + 1)
      state := { state with
        assignments := (interval.id, slot) :: state.assignments
        free := free
        nextLocal := nextLocal
        expireAt := state.expireAt.modify interval.finish (·.push slot)
      }
    for expired in state.expireAt[pos]! do
      state := { state with free := expired :: state.free }
  return { state with assignments := state.assignments.reverse }

private def wlAllocateUnique (bodyCount paramCount : Nat) (startsAt : Array (List WLInterval)) : WLAllocState := Id.run do
  let mut state : WLAllocState := {
    assignments := []
    expireAt := Array.replicate (bodyCount + 1) #[]
    free := []
    nextLocal := paramCount
  }
  for pos in [:bodyCount + 1] do
    for interval in startsAt[pos]! do
      state := { state with
        assignments := (interval.id, state.nextLocal) :: state.assignments
        nextLocal := state.nextLocal + 1
      }
  return { state with assignments := state.assignments.reverse }

def wlPlan (input : WLInput) : WLResult :=
  let (defs, ordered) := wlScanDefs input.defs
  let uses := wlScanUses input.uses
  let intervals := wlIntervals input defs uses ordered
  let startsAt := wlStartsAt input.bodyCount intervals
  let allocated :=
    if input.reuse then
      wlAllocateReuse input.bodyCount input.paramCount startsAt
    else
      wlAllocateUnique input.bodyCount input.paramCount startsAt
  let scratch := allocated.nextLocal
  ⟨allocated.assignments, scratch, scratch + 8⟩

def wlOverlaps (a b : WLInterval) : Bool :=
  a.start <= b.finish && b.start <= a.finish

private def wlLookup (id : Nat) (assignments : List (Nat × Nat)) : Nat :=
  match assignments.find? (·.1 == id) with
  | some pair => pair.2
  | none => 0

private def wlLinearInput (reuse : Bool) : WLInput := {
  paramCount := 2
  bodyCount := 6
  reuse := reuse
  defs := [(10, 0), (11, 2), (12, 4)]
  uses := [(10, 1), (11, 3), (12, 5)]
  boundaries := []
  loops := []
}

theorem wlStraight_line_disjoint_values_reuse_slots_but_reserve_parameters :
    wlPlan (wlLinearInput true) = ⟨[(10, 2), (11, 2), (12, 2)], 3, 11⟩ := by
  simp [wlPlan, wlLinearInput, wlScanDefs, wlScanUses, wlRecordSpan, wlIntervals,
    wlExtendInterval, wlBoundaryInRange, Std.HashMap.getD_insert, Std.HashMap.getElem_insert]
  decide +kernel

theorem wlOverlapping_loop_carried_values_do_not_share_slots :
    let input : WLInput := {
      paramCount := 1
      bodyCount := 8
      reuse := true
      defs := [(10, 0), (11, 1)]
      uses := [(10, 6), (11, 6)]
      boundaries := [3]
      loops := [(2, 5)]
    }
    let result := wlPlan input
    (wlLookup 10 result.assignments, wlLookup 11 result.assignments, result.scratchLocal) = (1, 2, 3) := by
  simp [wlPlan, wlScanDefs, wlScanUses, wlRecordSpan, wlIntervals,
    wlExtendInterval, wlBoundaryInRange, Std.HashMap.getD_insert, Std.HashMap.getElem_insert]
  decide +kernel

theorem wlDisabled_reuse_gives_every_expression_a_unique_slot :
    wlPlan (wlLinearInput false) = ⟨[(10, 2), (11, 3), (12, 4)], 5, 13⟩ := by
  simp [wlPlan, wlLinearInput, wlScanDefs, wlScanUses, wlRecordSpan, wlIntervals,
    wlExtendInterval, wlBoundaryInRange, Std.HashMap.getD_insert, Std.HashMap.getElem_insert]
  decide +kernel

end ParserProofs.WasmLocalSlots

namespace ParserProofs.WasmMemberThunk

structure Thunk where
  helper : String
  arity : Nat
  deriving DecidableEq, Repr

private inductive Owner
  | set | list | collection | map | entry | any | other

private def classify (ancestor owner : String) : Owner :=
  match owner, ancestor with
  | "Set", _ | "MutableSet", _ | "AbstractSet", _ | "AbstractMutableSet", _
  | "HashSet", _ | "LinkedHashSet", _ => .set
  | "List", _ | "MutableList", _ | "AbstractList", _ | "AbstractMutableList", _
  | "ArrayList", _ | "LinkedList", _ => .list
  | "Collection", _ | "MutableCollection", _ | "AbstractCollection", _
  | "AbstractMutableCollection", _ | "Iterable", _ | "MutableIterable", _ => .collection
  | "Map", _ | "MutableMap", _ | "AbstractMap", _ | "AbstractMutableMap", _
  | "HashMap", _ | "LinkedHashMap", _ => .map
  | "Entry", "Map" | "MutableEntry", "MutableMap" => .entry
  | "Any", _ => .any
  | _, _ => .other

private def Owner.isIterable : Owner → Bool
  | .set | .list | .collection => true
  | _ => false

private def Owner.isCollection : Owner → Bool
  | .map => true
  | owner => owner.isIterable

private def knownThunk (owner : Owner) (member : String) : Option Thunk :=
  match owner, member with
  | .any, "equals" => some ⟨"__kk_wasm_identity_eq", 2⟩
  | _, "equals" => if owner.isCollection then some ⟨"__kk_wasm_elem_eq", 2⟩ else none
  | .any, "hashCode" => some ⟨"__kk_wasm_identity_hash", 1⟩
  | _, "hashCode" => if owner.isCollection then some ⟨"__kk_wasm_collection_hash", 1⟩ else none
  | .any, "toString" | .entry, "toString" => some ⟨"__kk_wasm_obj_to_string", 1⟩
  | _, "toString" => if owner.isCollection then some ⟨"__kk_wasm_obj_to_string", 1⟩ else none
  | _, "iterator" => if owner.isIterable then some ⟨"kk_iterable_iterator", 1⟩ else none
  | .map, "size" => some ⟨"__kk_map_size", 1⟩
  | _, "size" => if owner.isIterable then some ⟨"__kk_set_size", 1⟩ else none
  | .map, "isEmpty" => some ⟨"__kk_map_is_empty", 1⟩
  | _, "isEmpty" => if owner.isIterable then some ⟨"__kk_set_is_empty", 1⟩ else none
  | _, "contains" => if owner.isIterable then some ⟨"__kk_set_contains", 2⟩ else none
  | _, "containsAll" => if owner.isIterable then some ⟨"__kk_wasm_contains_all", 2⟩ else none
  | .map, "containsKey" => some ⟨"__kk_map_contains_key", 2⟩
  | .map, "containsValue" => some ⟨"__kk_map_contains_value", 2⟩
  | .map, "keys" => some ⟨"__kk_map_keys", 1⟩
  | .map, "values" => some ⟨"__kk_map_values", 1⟩
  | .map, "entries" => some ⟨"__kk_map_entries", 1⟩
  | .map, "get" => some ⟨"__kk_map_get", 2⟩
  | .list, "get" => some ⟨"__kk_list_get", 2⟩
  | .map, "put" => some ⟨"__kk_mutable_map_put", 3⟩
  | .set, "remove" => some ⟨"__kk_mutable_set_remove", 2⟩
  | .map, "remove" => some ⟨"__kk_mutable_map_remove", 2⟩
  | .map, "clear" => some ⟨"__kk_mutable_map_clear", 1⟩
  | _, "clear" => if owner.isIterable then some ⟨"__kk_mutable_set_clear", 1⟩ else none
  | .set, "add" => some ⟨"__kk_mutable_set_add", 2⟩
  | .list, "add" => some ⟨"__kk_mutable_list_add", 2⟩
  | .list, "subList" => some ⟨"kk_list_subList", 3⟩
  | .list, "indexOf" => some ⟨"__kk_list_index_of", 2⟩
  | .list, "lastIndexOf" => some ⟨"__kk_list_last_index_of", 2⟩
  | .entry, "key" | .entry, "component1" => some ⟨"__kk_pair_first", 1⟩
  | .entry, "value" | .entry, "component2" => some ⟨"__kk_pair_second", 1⟩
  | .entry, "setValue" => some ⟨"__kk_mutable_map_entry_setValue", 2⟩
  | _, _ => none

private def candidate (fqName : List String) : Option Thunk :=
  if fqName.head? == some "kotlin" then
    match fqName.reverse with
    | member :: owner :: ancestor :: _ => knownThunk (classify ancestor owner) member
    | _ => none
  else none

def select (fqName : List String) (parameterCount : Option Nat) : Option Thunk :=
  (candidate fqName).filter fun thunk =>
    parameterCount.all fun count => count + 1 == thunk.arity

theorem select_arity {fqName : List String} {parameterCount : Nat} {thunk : Thunk}
    (h : select fqName (some parameterCount) = some thunk) :
    thunk.arity = parameterCount + 1 := by
  cases hCandidate : candidate fqName with
  | none => simp [select, hCandidate, Option.filter] at h
  | some found =>
    by_cases arity : parameterCount + 1 = found.arity
    · simp [select, hCandidate, Option.filter, Option.all, arity] at h
      subst thunk
      exact arity.symm
    · simp [select, hCandidate, Option.filter, Option.all, arity] at h

theorem select_outside_kotlin {fqName : List String} (parameterCount : Option Nat)
    (h : fqName.head? ≠ some "kotlin") : select fqName parameterCount = none := by
  simp [select, candidate, h]

end ParserProofs.WasmMemberThunk

namespace ParserProofs.WasmTableSlots

/-- First zero-based occurrence of a function in the element table. -/
def wtSlotOf? (function : Nat) : List Nat → Option Nat :=
  List.idxOf? function

/-- Register one function reference. Existing entries keep their slot; fresh
    functions receive the first unused slot, which is the current table length. -/
def wtRegister (table : List Nat) (function : Nat) : Nat × List Nat :=
  match wtSlotOf? function table with
  | some slot => (slot, table)
  | none => (table.length, table ++ [function])

/-- Plan a module table from the ordered stream of function references. -/
def wtPlan (references : List Nat) : List Nat :=
  references.foldl (fun table function => (wtRegister table function).2) []

theorem wtRegister_reuses_existing_slot
    (table : List Nat) (function slot : Nat)
    (h : wtSlotOf? function table = some slot) :
    wtRegister table function = (slot, table) := by
  simp [wtRegister, h]

theorem wtRegister_appends_at_first_free_slot
    (table : List Nat) (function : Nat)
    (h : wtSlotOf? function table = none) :
    wtRegister table function = (table.length, table ++ [function]) := by
  simp [wtRegister, h]

theorem wtDuplicate_references_keep_first_slot_and_table :
    wtPlan [4, 2, 4, 9, 2] = [4, 2, 9] := by
  decide

theorem wtElement_lookup_round_trips_registered_functions :
    let table := wtPlan [4, 2, 4, 9, 2]
    (table[0]?, table[1]?, table[2]?, table.length) = (some 4, some 2, some 9, 3) := by
  decide

theorem wtEmpty_table_stays_empty :
    wtPlan [] = [] := by
  decide

end ParserProofs.WasmTableSlots
