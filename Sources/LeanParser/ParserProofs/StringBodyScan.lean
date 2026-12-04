import ParserProofs.Runtime.LexerByteScans
import ParserProofs.TemplateIdentifier

namespace ParserProofs

abbrev SBEvent := Nat × Nat × Nat

/- Scan event layout (type, byte start, byte end), relative to the current segment.
   0: text, 1: closing quote, 2: escape, 3: invalid escape, 4: newline,
   5: braced interpolation, 6: simple name (includes the name except for a
   backticked name, where the caller scans from end), 7: unterminated string. -/

def sbIsSimpleEscape (b : UInt8) : Bool :=
  b == 0x6E || b == 0x74 || b == 0x72 || b == 0x22 || b == 0x27 || b == 0x5C || b == 0x24 || b == 0x62

private def sbFinish (pos segStart : Nat) (event : SBEvent) (acc : List SBEvent) : List SBEvent :=
  let acc := if pos > segStart then (0, segStart, pos) :: acc else acc
  (event :: acc).reverse

@[specialize] private def sbScan (read : Nat → UInt8) (scalarAt : Nat → UInt32)
    (limit pos segStart : Nat) (acc : List SBEvent) : List SBEvent :=
  if pos < limit then
    let b := read pos
    if b == 0x22 then
      sbFinish pos segStart (1, pos, pos + 1) acc
    else if b == 0x0A || b == 0x0D then
      sbScan read scalarAt limit (pos + 1) segStart ((4, pos, pos + 1) :: acc)
    else if b == 0x5C then
      if pos + 1 < limit then
        let next := read (pos + 1)
        if next == 0x75 then
          let advance := if pos + 6 ≤ limit then 6 else 2
          let stop := pos + advance
          let valid := if pos + 6 ≤ limit then
            (Runtime.LexerByteScans.scanUnicodeEscape
              ⟨5, next, read (pos + 2), read (pos + 3), read (pos + 4), read (pos + 5)⟩).isSome
            else false
          let (kind, segment) := if valid then (2, segStart) else (3, stop)
          sbScan read scalarAt limit stop segment ((kind, pos, stop) :: acc)
        else
          let stop := pos + 2
          let (kind, segment) := if sbIsSimpleEscape next then (2, segStart) else (3, stop)
          sbScan read scalarAt limit stop segment ((kind, pos, stop) :: acc)
      else
        sbFinish limit segStart (7, limit, limit) ((2, pos, pos + 1) :: acc)
    else if b == 0x24 && pos + 1 < limit then
      let nameStart := pos + 1
      let next := read nameStart
      if next == 0x7B then
        sbFinish pos segStart (5, pos, pos + 2) acc
      else if next == 0x60 then
        sbFinish pos segStart (6, pos, nameStart) acc
      else
        let nameEnd := TemplateIdentifier.scan scalarAt limit nameStart true
        if nameEnd > nameStart then
          sbFinish pos segStart (6, pos, nameEnd) acc
        else
          sbScan read scalarAt limit nameStart segStart acc
    else
      sbScan read scalarAt limit (pos + 1) segStart acc
  else
    sbFinish pos segStart (7, pos, pos) acc
termination_by limit - pos
decreasing_by all_goals simp_wf; first | omega | (split <;> omega)

@[specialize] def sbScanBody (read : Nat → UInt8) (scalarAt : Nat → UInt32) (count : Nat) : List SBEvent :=
  sbScan read scalarAt count 0 0 []

end ParserProofs
