import ParserProofs.StringBodyScan

set_option warningAsError true

/-!
FFI wrapper for the regular-string body scan.

Input words: `[count, word(0), ..., word(count-1)]` — the byte words of the
string body starting just after the opening quote.
Output words: `[terminated, consumed, eventCount, per event (type, start, end)]`.
-/
namespace ParserProofs.Runtime.StringBodyScanFFI

open ParserProofs

@[extern "kswiftk_lean_string_body_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_string_body_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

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

@[export kswiftk_lean_string_body_scan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let mut words : Array Nat := Array.mkEmpty count
  for i in [0:count] do
    words := words.push (readWord context (UInt64.ofNat (1 + i))).toNat
  let (events, consumed, terminated) := scanBodyFast words
  writeWord context (if terminated then 1 else 0)
  writeWord context (UInt64.ofNat consumed)
  writeWord context (UInt64.ofNat events.size)
  for (ty, s, e) in events do
    writeWord context (UInt64.ofNat ty)
    writeWord context (UInt64.ofNat s)
    writeWord context (UInt64.ofNat e)
  return UInt64.ofNat (3 + 3 * events.size)

end ParserProofs.Runtime.StringBodyScanFFI
