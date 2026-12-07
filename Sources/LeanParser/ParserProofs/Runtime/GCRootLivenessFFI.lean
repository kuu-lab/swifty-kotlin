import Init.Data.BitVec.Lemmas

set_option warningAsError true

namespace ParserProofs.Runtime.GCRootLivenessFFI

@[extern "kswiftk_lean_gc_root_liveness_input"]
opaque input (context index : USize) : UInt64

@[extern "kswiftk_lean_gc_root_liveness_get"]
opaque getWord (context : USize) (live : Bool) (index : USize) : IO UInt64

@[extern "kswiftk_lean_gc_root_liveness_set"]
opaque setWord (context : USize) (live : Bool) (index : USize) (word : UInt64) : IO Unit

def transfer (gen kill liveOut : UInt64) : UInt64 := gen ||| (liveOut &&& ~~~kill)

theorem transfer_bit (gen kill liveOut : UInt64) (i : Nat) (h : i < 64) :
    (transfer gen kill liveOut).toBitVec.getLsbD i =
      (gen.toBitVec.getLsbD i || (liveOut.toBitVec.getLsbD i && !kill.toBitVec.getLsbD i)) := by
  simp [transfer, UInt64.toBitVec_or, UInt64.toBitVec_and,
    UInt64.toBitVec_not, BitVec.getLsbD_or, BitVec.getLsbD_and, BitVec.getLsbD_not, h]

private partial def propagate (ctx : USize) (succ pred : Array (Array Nat))
    (words : Nat) (initial : Array Nat) : IO Unit := do
  let mut pending := initial
  let mut queued := Array.replicate succ.size true
  let size := succ.size * words
  while !pending.isEmpty do
    let b := pending.back!
    pending := pending.pop
    queued := queued.set! b false
    let mut changed := false
    for w in [:words] do
      let idx := (b * words + w).toUSize
      let mut liveOut := 0
      for s in succ[b]! do
        liveOut := liveOut ||| (← getWord ctx true (s * words + w).toUSize)
      let liveIn := transfer (← getWord ctx false idx) (← getWord ctx false (size.toUSize + idx)) liveOut
      setWord ctx true (size.toUSize + idx) liveOut
      if liveIn != (← getWord ctx true idx) then
        changed := true
        setWord ctx true idx liveIn
    if changed then
      for p in pred[b]! do
        if !queued[p]! then
          queued := queued.set! p true
          pending := pending.push p

-- Input: block count, root count, then successor count, successors, event count and events per block.
-- Each event is twice a root index plus 0 for a use or 1 for a definition, in instruction order.
-- Both buffers store block-major rows, with all gen/live-in rows before all kill/live-out rows.
@[export kswiftk_lean_gc_root_liveness_compute]
def compute (ctx count : USize) : IO UInt64 := do
  let blocks := (input ctx 0).toNat
  let roots := (input ctx 1).toNat
  let words := (roots + 63) / 64
  let size := blocks * words
  let mut cursor := 2
  let mut succ := Array.replicate blocks #[]
  let mut pred := Array.replicate blocks #[]
  for b in [:blocks] do
    if cursor >= count.toNat then return (18446744073709551615 : UInt64)
    let edges := (input ctx cursor.toUSize).toNat
    cursor := cursor + 1
    if cursor + edges >= count.toNat then return (18446744073709551615 : UInt64)
    for _ in [:edges] do
      let s := (input ctx cursor.toUSize).toNat
      cursor := cursor + 1
      if s >= blocks then return (18446744073709551615 : UInt64)
      succ := succ.modify b (·.push s)
      pred := pred.modify s (·.push b)
    let events := (input ctx cursor.toUSize).toNat
    cursor := cursor + 1
    if cursor + events > count.toNat then return (18446744073709551615 : UInt64)
    for _ in [:events] do
      let event := input ctx cursor.toUSize
      cursor := cursor + 1
      let bit := (event >>> 1).toNat
      if bit >= roots then return (18446744073709551615 : UInt64)
      let idx := (b * words + bit / 64).toUSize
      let mask := (1 : UInt64) <<< (bit % 64).toUInt64
      let killIdx := size.toUSize + idx
      let kill ← getWord ctx false killIdx
      if event &&& 1 == 1 then
        setWord ctx false killIdx (kill ||| mask)
      else if kill &&& mask == 0 then
        setWord ctx false idx ((← getWord ctx false idx) ||| mask)
  if cursor != count.toNat then return (18446744073709551615 : UInt64)
  propagate ctx succ pred words (Array.range blocks)
  return (2 * size).toUInt64

end ParserProofs.Runtime.GCRootLivenessFFI
