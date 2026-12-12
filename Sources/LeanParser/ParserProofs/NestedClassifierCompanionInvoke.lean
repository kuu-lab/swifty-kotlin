set_option warningAsError true

/-!
# Nested-classifier companion `invoke` target planning

This module models the selection rule used by qualified nested-classifier
calls such as `Owner.Nested(...)`. Three receiver slots are considered in
source priority order:

1. the nested object itself, when the classifier is an object,
2. the hidden `$CompanionBlocks` object,
3. the source companion object.

The host keeps all symbol-table queries lazy: it asks Lean for the ordered
present slots, then probes one slot at a time and stops at the first slot
whose collected `invoke` members include at least one `operator` candidate.
Only after that point does it run the existing visibility classifier. Lean
also owns the terminal visibility decision: visible candidates proceed to
overload resolution, an invisible-only first candidate set produces exactly
one visibility diagnostic and stops the call, and a fully dropped candidate
set produces no target without considering later receiver slots.
-/

namespace ParserProofs.NestedClassifierCompanionInvoke

def modeSlots : Nat := 0
def modeOperators : Nat := 1
def modeVisibility : Nat := 2

def slotObjectSelf : Nat := 0
def slotCompanionBlock : Nat := 1
def slotCompanion : Nat := 2

def statusVisible : Nat := 0
def statusInvisible : Nat := 1
def statusDropped : Nat := 2

def actionProceed : Nat := 0
def actionVisibilityError : Nat := 1
def actionEmptyAfterVisibility : Nat := 2

/-- Presence facts for the three receiver slots. The host computes these
facts eagerly, exactly as the previous array literal did; candidate lookup
remains per-slot and lazy. -/
structure SlotPresence where
  objectSelf : Bool
  companionBlock : Bool
  companion : Bool
  deriving DecidableEq, Repr

/-- The priority order required by the qualified nested-classifier call
rule. Duplicated receiver symbols are deliberately not coalesced: the old
implementation probed duplicate slots in separate iterations. -/
def slotOrder : List Nat := [slotObjectSelf, slotCompanionBlock, slotCompanion]

/-- Present receiver slots in priority order. -/
def presentSlots (presence : SlotPresence) : List Nat :=
  (if presence.objectSelf then [slotObjectSelf] else []) ++
    (if presence.companionBlock then [slotCompanionBlock] else []) ++
    (if presence.companion then [slotCompanion] else [])

/-- Indexes of operator `invoke` candidates, preserving lookup order. -/
def operatorIndices (operators : List Bool) : List Nat :=
  (List.range operators.length).filter fun index => operators.getD index false

/-- Indexes whose externally computed visibility disposition is `status`. -/
def indicesWithStatus (statuses : List Nat) (status : Nat) : List Nat :=
  (List.range statuses.length).filter fun index => statuses.getD index statusDropped == status

structure VisibilityPlan where
  action : Nat
  firstInvisibleIndex : Nat
  visibleIndices : List Nat
  invisibleIndices : List Nat
  deriving DecidableEq, Repr

/-- The terminal action for the first slot with operator candidates. -/
def visibilityAction (visible invisible : List Nat) : Nat :=
  if visible.isEmpty then
    if invisible.isEmpty then actionEmptyAfterVisibility else actionVisibilityError
  else
    actionProceed

/-- Partition operator candidates by visibility while retaining the original
candidate order in each partition. `dropped` candidates model declarations
that the existing visibility filter discards before producing either output
(hidden compatibility factories or missing symbols). -/
def planVisibility (statuses : List Nat) : VisibilityPlan :=
  let visible := indicesWithStatus statuses statusVisible
  let invisible := indicesWithStatus statuses statusInvisible
  let firstInvisible := match invisible with
    | [] => statuses.length
    | index :: _ => index
  {
    action := visibilityAction visible invisible
    firstInvisibleIndex := firstInvisible
    visibleIndices := visible
    invisibleIndices := invisible
  }

/-- Facts for one receiver slot in the whole-search specification. -/
structure SlotProbe where
  present : Bool
  operators : List Bool
  deriving DecidableEq, Repr

/-- A slot stops receiver probing only when it exists and yields at least
one operator `invoke` candidate. Visibility is intentionally irrelevant at
this stage. -/
def stopsAtSlot (probe : SlotProbe) : Bool :=
  probe.present && !(operatorIndices probe.operators).isEmpty

/-- Whole-search specification over an ordered slot list. The host's loop is
the iterative realization of this specification; later slots are never
queried after the first `some` result. -/
def firstOperatorSlot (probe : Nat → SlotProbe) (order : List Nat) : Option Nat :=
  order.find? fun slot => stopsAtSlot (probe slot)

theorem presentSlots_strictly_ordered (presence : SlotPresence) :
    (presentSlots presence).Pairwise (· < ·) := by
  cases presence with
  | mk objectSelf companionBlock companion =>
    cases objectSelf <;> cases companionBlock <;> cases companion <;> native_decide

theorem operatorIndices_strictly_ordered (operators : List Bool) :
    (operatorIndices operators).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem indices_with_status_strictly_ordered (statuses : List Nat) (status : Nat) :
    (indicesWithStatus statuses status).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem mem_operatorIndices_iff (operators : List Bool) (index : Nat) :
    index ∈ operatorIndices operators ↔ index < operators.length ∧ operators.getD index false = true := by
  simp [operatorIndices]

theorem mem_indicesWithStatus_iff (statuses : List Nat) (status index : Nat) :
    index ∈ indicesWithStatus statuses status ↔
      index < statuses.length ∧ statuses.getD index statusDropped = status := by
  simp [indicesWithStatus]

theorem visibility_error_requires_no_visible_and_an_invisible
    (visible invisible : List Nat)
    (noVisible : visible = [])
    (hasInvisible : invisible ≠ []) :
    visibilityAction visible invisible = actionVisibilityError := by
  simp [visibilityAction, noVisible, hasInvisible]

theorem visible_candidates_proceed_even_with_invisible_tail
    (visible invisible : List Nat)
    (hasVisible : visible ≠ []) :
    visibilityAction visible invisible = actionProceed := by
  simp [visibilityAction, hasVisible]

-- All three receiver kinds retain the object → companion-block → companion
-- priority order.
theorem all_slots_priority_instance :
    presentSlots { objectSelf := true, companionBlock := true, companion := true } =
      [slotObjectSelf, slotCompanionBlock, slotCompanion] := by
  native_decide

-- Without a nested object receiver, the hidden companion-block object is
-- still ahead of the source companion object.
theorem companion_block_precedes_companion_instance :
    presentSlots { objectSelf := false, companionBlock := true, companion := true } =
      [slotCompanionBlock, slotCompanion] := by
  native_decide

-- Non-operator members do not stop the search; a later operator member does.
theorem first_operator_slot_skips_non_operator_instance :
    firstOperatorSlot
      (fun slot =>
        if slot = slotObjectSelf then { present := true, operators := [false] }
        else if slot = slotCompanionBlock then { present := true, operators := [false, true] }
        else { present := true, operators := [true] })
      [slotObjectSelf, slotCompanionBlock, slotCompanion] = some slotCompanionBlock := by
  native_decide

-- An invisible-only operator set selects the diagnostic action and reports
-- the first invisible candidate in candidate order, not the first row overall.
theorem invisible_only_visibility_plan_instance :
    planVisibility [statusDropped, statusInvisible, statusInvisible] =
      {
        action := actionVisibilityError
        firstInvisibleIndex := 1
        visibleIndices := []
        invisibleIndices := [1, 2]
      } := by
  native_decide

-- A visible candidate proceeds even when later candidates are invisible.
theorem visible_visibility_plan_instance :
    planVisibility [statusInvisible, statusVisible, statusInvisible] =
      {
        action := actionProceed
        firstInvisibleIndex := 0
        visibleIndices := [1]
        invisibleIndices := [0, 2]
      } := by
  native_decide

-- Candidates dropped by the compatibility-visibility filter still select the
-- slot, but produce no call target and no visibility diagnostic.
theorem dropped_only_visibility_plan_instance :
    planVisibility [statusDropped, statusDropped] =
      {
        action := actionEmptyAfterVisibility
        firstInvisibleIndex := 2
        visibleIndices := []
        invisibleIndices := []
      } := by
  native_decide

def readNat (words : Array UInt64) (index : Nat) : Nat :=
  ((words[index]?).getD 0).toNat

def readBools (words : Array UInt64) (start count : Nat) : Option (List Bool) :=
  (List.range count).mapM fun offset =>
    match readNat words (start + offset) with
    | 0 => some false
    | 1 => some true
    | _ => none

def readStatuses (words : Array UInt64) (start count : Nat) : Option (List Nat) :=
  (List.range count).mapM fun offset =>
    let status := readNat words (start + offset)
    if status <= statusDropped then some status else none

def decodeSlotPresence (words : Array UInt64) : Option SlotPresence := do
  if words.size != 4 then none else
  let objectSelf ← readBools words 1 1
  let companionBlock ← readBools words 2 1
  let companion ← readBools words 3 1
  match objectSelf, companionBlock, companion with
  | [objectSelf], [companionBlock], [companion] =>
    some { objectSelf := objectSelf, companionBlock := companionBlock, companion := companion }
  | _, _, _ => none

def decodeOperatorFlags (words : Array UInt64) : Option (List Bool) := do
  if words.size < 2 then none else
  let count := readNat words 1
  if words.size != 2 + count then none else
  readBools words 2 count

def decodeVisibilityStatuses (words : Array UInt64) : Option (List Nat) := do
  if words.size < 2 then none else
  let count := readNat words 1
  if words.size != 2 + count then none else
  readStatuses words 2 count

def encodeNats (values : List Nat) : Array UInt64 :=
  values.toArray.map UInt64.ofNat

def encodeVisibilityPlan (plan : VisibilityPlan) : Array UInt64 :=
  encodeNats ([plan.action, plan.firstInvisibleIndex,
    plan.visibleIndices.length, plan.invisibleIndices.length] ++
    plan.visibleIndices ++ plan.invisibleIndices)

/-- Transport entry point. Malformed rows produce an empty array; valid slot
and operator queries may legitimately produce an empty array as their result. -/
def planWords (words : Array UInt64) : Array UInt64 :=
  if readNat words 0 = modeSlots then
    match decodeSlotPresence words with
    | none => #[]
    | some presence => encodeNats (presentSlots presence)
  else if readNat words 0 = modeOperators then
    match decodeOperatorFlags words with
    | none => #[]
    | some operators => encodeNats (operatorIndices operators)
  else if readNat words 0 = modeVisibility then
    match decodeVisibilityStatuses words with
    | none => #[]
    | some statuses => encodeVisibilityPlan (planVisibility statuses)
  else
    #[]

end ParserProofs.NestedClassifierCompanionInvoke
