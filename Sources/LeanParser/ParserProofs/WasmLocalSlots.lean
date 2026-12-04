import Std.Data.HashMap.Basic
import Std.Data.HashSet.Basic

set_option warningAsError true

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
  intervals.foldl (fun rows interval => rows.modify interval.start fun row => row ++ [interval]) empty

private structure WLAllocState where
  assignments : List (Nat × Nat)
  expireAt : Array (List Nat)
  free : List Nat
  nextLocal : Nat

private def wlAllocateReuse (bodyCount paramCount : Nat) (startsAt : Array (List WLInterval)) : WLAllocState := Id.run do
  let mut state : WLAllocState := {
    assignments := []
    expireAt := Array.replicate (bodyCount + 1) []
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
        expireAt := state.expireAt.modify interval.finish fun row => row ++ [slot]
      }
    for expired in state.expireAt[pos]! do
      state := { state with free := expired :: state.free }
  return { state with assignments := state.assignments.reverse }

private def wlAllocateUnique (bodyCount paramCount : Nat) (startsAt : Array (List WLInterval)) : WLAllocState := Id.run do
  let mut state : WLAllocState := {
    assignments := []
    expireAt := Array.replicate (bodyCount + 1) []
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
  native_decide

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
  native_decide

theorem wlDisabled_reuse_gives_every_expression_a_unique_slot :
    wlPlan (wlLinearInput false) = ⟨[(10, 2), (11, 3), (12, 4)], 5, 13⟩ := by
  native_decide

end ParserProofs.WasmLocalSlots
