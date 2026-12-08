import Std.Data.HashMap
import Std.Data.HashSet
import ParserProofs.WasmLocalSlots

set_option warningAsError true

namespace ParserProofs.Runtime.WasmLocalSlotsFFI

open ParserProofs.WasmLocalSlots

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private structure FastSpan where
  first : Nat
  last : Nat
  deriving Inhabited

private structure FastInterval where
  id : Nat
  start : Nat
  finish : Nat
  deriving Inhabited

private def readNat (context : USize) (inputCount index : Nat) (label : String) : IO Nat := do
  if index >= inputCount then
    throw (IO.userError s!"Wasm local slots expects {label}")
  return (readInput context (UInt64.ofNat index)).toNat

private def readPairsArray (context : USize) (inputCount index count : Nat) : IO (Array (Nat × Nat) × Nat) := do
  if index > inputCount || count * 2 > inputCount - index then
    throw (IO.userError "Wasm local slots input ended inside a pair list")
  let mut out : Array (Nat × Nat) := Array.mkEmpty count
  for offset in [:count] do
    let first := (readInput context (UInt64.ofNat (index + offset * 2))).toNat
    let second := (readInput context (UInt64.ofNat (index + offset * 2 + 1))).toNat
    out := out.push (first, second)
  return (out, index + count * 2)

private def readNatsArray (context : USize) (inputCount index count : Nat) : IO (Array Nat × Nat) := do
  if index > inputCount || count > inputCount - index then
    throw (IO.userError "Wasm local slots input ended inside a word list")
  let mut out : Array Nat := Array.mkEmpty count
  for offset in [:count] do
    out := out.push (readInput context (UInt64.ofNat (index + offset))).toNat
  return (out, index + count)

private def hasBoundaryInRange (sortedBoundaries : Array Nat) (start finish : Nat) : Bool := Id.run do
  let n := sortedBoundaries.size
  if n == 0 || start > finish then
    return false
  let mut lo : Nat := 0
  let mut hi : Nat := n
  while lo < hi do
    let mid := lo + (hi - lo) / 2
    if sortedBoundaries[mid]! < start then
      lo := mid + 1
    else
      hi := mid
  return lo < n && sortedBoundaries[lo]! <= finish

private def recordSpan (spans : Std.HashMap Nat FastSpan) (id pos : Nat) : Std.HashMap Nat FastSpan :=
  match spans[id]? with
  | some span => spans.insert id ⟨min span.first pos, max span.last pos⟩
  | none => spans.insert id ⟨pos, pos⟩

private def planFast (paramCount bodyCount : Nat) (reuse : Bool)
    (defs uses : Array (Nat × Nat)) (boundaries : Array Nat) (loops : Array (Nat × Nat)) :
    Array (Nat × Nat) × Nat × Nat := Id.run do
  let mut defSpans : Std.HashMap Nat FastSpan := {}
  let mut seen : Std.HashSet Nat := {}
  let mut ordered : Array Nat := #[]
  for (id, pos) in defs do
    defSpans := recordSpan defSpans id pos
    if !seen.contains id then
      seen := seen.insert id
      ordered := ordered.push id

  let mut useSpans : Std.HashMap Nat FastSpan := {}
  for (id, pos) in uses do
    useSpans := recordSpan useSpans id pos

  let sortedBoundaries := boundaries.qsort (· < ·)

  let mut startsAt : Array (Array FastInterval) := Array.replicate (bodyCount + 1) #[]
  for id in ordered do
    let defSpan := defSpans.getD id ⟨0, 0⟩
    let useSpan := useSpans[id]?
    let initialStart := match useSpan with
      | some span => min span.first defSpan.first
      | none => defSpan.first
    let initialFinish := match useSpan with
      | some span => max span.last defSpan.last
      | none => defSpan.last
    let useBeforeDef := match useSpan with
      | some span => span.first < defSpan.first
      | none => false
    let crossesBoundary := hasBoundaryInRange sortedBoundaries initialStart initialFinish
    let mut loopStart := initialStart
    let mut loopFinish := initialFinish
    let mut coveredByLoop := false
    for (openPos, closePos) in loops do
      if loopStart <= closePos && loopFinish >= openPos then
        coveredByLoop := true
        if loopStart < openPos || useBeforeDef || crossesBoundary then
          loopStart := min loopStart openPos
          loopFinish := max loopFinish closePos
    let interval : FastInterval :=
      if useBeforeDef && !coveredByLoop then ⟨id, 0, bodyCount⟩
      else ⟨id, loopStart, loopFinish⟩
    if interval.start <= bodyCount then
      startsAt := startsAt.modify interval.start (·.push interval)

  let mut assignments : Array (Nat × Nat) := Array.mkEmpty ordered.size
  let mut nextLocal := paramCount
  if reuse then
    let mut expireAt : Array (Array Nat) := Array.replicate (bodyCount + 1) #[]
    let mut free : List Nat := []
    for pos in [:bodyCount + 1] do
      for interval in startsAt[pos]! do
        let slot ← match free with
          | reused :: rest =>
            free := rest
            pure reused
          | [] =>
            let s := nextLocal
            nextLocal := nextLocal + 1
            pure s
        assignments := assignments.push (interval.id, slot)
        if interval.finish <= bodyCount then
          expireAt := expireAt.modify interval.finish (·.push slot)
      for expired in expireAt[pos]! do
        free := expired :: free
  else
    for pos in [:bodyCount + 1] do
      for interval in startsAt[pos]! do
        assignments := assignments.push (interval.id, nextLocal)
        nextLocal := nextLocal + 1

  let scratch := nextLocal
  return (assignments, scratch, scratch + 8)

/-- Input is `paramCount, bodyCount, reuse`, then counted definition/use
    `(expression, position)` pairs, boundary positions, and counted loop
    `(open, close)` pairs. Output is an assignment count, `(expression, local)`
    pairs, then scratch and next-local values. -/
@[export kswiftk_lean_wasm_local_slots_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  let paramCount ← readNat context total 0 "a parameter count"
  let bodyCount ← readNat context total 1 "a body count"
  let reuseWord ← readNat context total 2 "a reuse flag"
  if reuseWord > 1 then
    throw (IO.userError "Wasm local slots reuse flag is not Boolean")
  let defCount ← readNat context total 3 "a definition count"
  let (defs, useCountIndex) ← readPairsArray context total 4 defCount
  let useCount ← readNat context total useCountIndex "a use count"
  let (uses, boundaryCountIndex) ← readPairsArray context total (useCountIndex + 1) useCount
  let boundaryCount ← readNat context total boundaryCountIndex "a boundary count"
  let (boundaries, loopCountIndex) ← readNatsArray context total (boundaryCountIndex + 1) boundaryCount
  let loopCount ← readNat context total loopCountIndex "a loop count"
  let (loops, finalIndex) ← readPairsArray context total (loopCountIndex + 1) loopCount
  if finalIndex != total then
    throw (IO.userError "Wasm local slots input has trailing words")
  let (assignments, scratchLocal, nextLocal) :=
    planFast paramCount bodyCount (reuseWord == 1) defs uses boundaries loops
  writeOutput context 0 (UInt64.ofNat assignments.size)
  let mut cursor : Nat := 1
  for (exprId, slot) in assignments do
    writeOutput context (UInt64.ofNat cursor) (UInt64.ofNat exprId)
    writeOutput context (UInt64.ofNat (cursor + 1)) (UInt64.ofNat slot)
    cursor := cursor + 2
  writeOutput context (UInt64.ofNat cursor) (UInt64.ofNat scratchLocal)
  writeOutput context (UInt64.ofNat (cursor + 1)) (UInt64.ofNat nextLocal)
  return UInt64.ofNat (cursor + 2)

end ParserProofs.Runtime.WasmLocalSlotsFFI
