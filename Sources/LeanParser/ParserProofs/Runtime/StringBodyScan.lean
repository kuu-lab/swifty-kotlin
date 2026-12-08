/-
Record-shaped regular-string body scan for the generated scan binding.
Events are flattened into the trailing array as (type, start, end) triplets.
-/
import ParserProofs.StringBodyScan

namespace ParserProofs.Runtime.StringBodyScan

open ParserProofs

structure Input where
  bytes : Array UInt64

structure Result where
  terminated : Bool
  consumed : UInt64
  events : Array UInt64

private def scanBodyFast (words : Array Nat) : Array (Nat × Nat × Nat) × Nat × Bool := Id.run do
  let count := words.size
  let mut events : Array (Nat × Nat × Nat) := #[]
  let mut pos : Nat := 0
  let mut segStart : Nat := 0
  let mut skip : Nat := 0
  while pos < count do
    if skip > 0 then
      skip := skip - 1
      pos := pos + 1
    else
      let w := words[pos]!
      let b := sbByte w
      if b == 0x22 then
        if pos > segStart then
          events := events.push (0, segStart, pos)
        events := events.push (1, pos, pos + 1)
        return (events, pos + 1, true)
      else if b == 0x0A || b == 0x0D then
        events := events.push (4, pos, pos + 1)
        pos := pos + 1
      else if b == 0x5C then
        if pos + 1 >= count then
          events := events.push (2, pos, pos + 1)
          pos := pos + 1
        else
          let next := words[pos + 1]!
          if sbByte next == 0x75 then
            if sbUniOracle w == 1 then
              let adv := Nat.max 2 (sbUniAdvance w)
              events := events.push (2, pos, pos + adv)
              skip := adv - 1
              pos := pos + 1
            else
              let adv := if count - pos >= 6 then 6 else 2
              events := events.push (3, pos, pos + adv)
              segStart := pos + adv
              skip := adv - 1
              pos := pos + 1
          else if sbIsSimpleEscape (sbByte next) then
            events := events.push (2, pos, pos + 2)
            skip := 1
            pos := pos + 1
          else
            let adv := if count - pos >= 2 then 2 else 1
            events := events.push (3, pos, pos + adv)
            segStart := pos + adv
            skip := adv - 1
            pos := pos + 1
      else if b == 0x24 then
        if pos + 1 < count then
          let next := words[pos + 1]!
          if sbByte next == 0x7B then
            if pos > segStart then
              events := events.push (0, segStart, pos)
            events := events.push (5, pos, pos + 2)
            return (events, pos, false)
          else if sbIsIdStart (sbByte next) then
            if pos > segStart then
              events := events.push (0, segStart, pos)
            events := events.push (6, pos, pos + 1)
            return (events, pos, false)
          else
            pos := pos + 1
        else
          pos := pos + 1
      else
        pos := pos + 1
  if pos > segStart then
    events := events.push (0, segStart, pos)
  events := events.push (7, pos, pos)
  return (events, pos, false)

-- @describe word
def run (input : Input) : Result :=
  let words := input.bytes.map UInt64.toNat
  let (events, consumed, terminated) := scanBodyFast words
  let flattened := events.foldl (fun acc (ty, s, e) =>
    acc.push (UInt64.ofNat ty) |>.push (UInt64.ofNat s) |>.push (UInt64.ofNat e)) #[]
  ⟨terminated, UInt64.ofNat consumed, flattened⟩

end ParserProofs.Runtime.StringBodyScan
