/-
KUU-4828: Lean port of the regular-string body scan in `scanString` —
the quote / newline / escape / template boundary structure over UTF-8
bytes, returned as ranges.

Per-byte input word packing:
  bits 0-7: the byte value
  bits 8-9: unicode-escape oracle at a backslash position whose next byte
            is `u` — 0 none, 1 valid, 2 invalid, 3 unavailable
  bits 16-23: valid-unicode total advance (1 + unicode length) when valid

Scan events (output triples type/start/end):
  0 segment        — body text range [start, end)
  1 closeQuote     — closing `"` at start; scan terminated
  2 escape         — `\` at start; end is past the escape sequence
  3 escapeInvalid  — invalid escape; diagnostic range, scan continues at end
  4 newlineError   — unescaped `\n`/`\r`; diagnostic range, scan continues
  5 templateStart  — `${` at start; the host language resumes after the
                     template expression (scanned by the caller)
  6 templateName   — `$` at start followed by an identifier-start byte
  7 unterminated   — input ended without a closing quote

The scan stops at the first template event or at termination; the caller
resumes it after handling the template. Escape-level validation results
arrive through the oracle bits; the scan's own proof obligations are the
boundary positions.
-/
namespace ParserProofs

inductive SBEvent where
  | segment | closeQuote | escape | escapeInvalid | newlineError
  | templateStart | templateName | unterminated
deriving Repr, DecidableEq

def sbByte (w : Nat) : Nat := w % 256
def sbUniOracle (w : Nat) : Nat := (w / 256) % 4
def sbUniAdvance (w : Nat) : Nat := (w / 65536) % 256

structure SBScanOutcome where
  events : List (Nat × Nat × Nat)
  consumed : Nat
  terminated : Bool
deriving Repr

def sbIsSimpleEscape (b : Nat) : Bool :=
  b == 0x6E || b == 0x74 || b == 0x72 || b == 0x22 || b == 0x27 || b == 0x5C || b == 0x24 || b == 0x62

def sbIsIdStart (b : Nat) : Bool :=
  (65 ≤ b && b ≤ 90) || (97 ≤ b && b ≤ 122) || b == 95 || b ≥ 128

private def sbPendingSegment (pos segStart : Nat) (acc : List (Nat × Nat × Nat)) :
    List (Nat × Nat × Nat) :=
  if pos > segStart then (0, segStart, pos) :: acc else acc

/-- One scan pass from a segment start. `skip` counts bytes that belong
    to a multi-byte escape sequence and must not be interpreted. The event
    accumulator is reversed while scanning and reversed once at termination. -/
def sbScan (skip : Nat) : List Nat → Nat → Nat → List (Nat × Nat × Nat) → SBScanOutcome
  | [], pos, segStart, acc =>
    let acc' := sbPendingSegment pos segStart acc
    ⟨((7, pos, pos) :: acc').reverse, pos, false⟩
  | w :: rest, pos, segStart, acc =>
    if skip > 0 then
      sbScan (skip - 1) rest (pos + 1) segStart acc
    else
      let b := sbByte w
      if b == 0x22 then
        let acc' := sbPendingSegment pos segStart acc
        ⟨((1, pos, pos + 1) :: acc').reverse, pos + 1, true⟩
      else if b == 0x0A || b == 0x0D then
        sbScan 0 rest (pos + 1) segStart ((4, pos, pos + 1) :: acc)
      else if b == 0x5C then
        match rest with
        | [] =>
          sbScan 0 rest (pos + 1) segStart ((2, pos, pos + 1) :: acc)
        | next :: _ =>
          if sbByte next == 0x75 then
            if sbUniOracle w == 1 then
              let adv := Nat.max 2 (sbUniAdvance w)
              sbScan (adv - 1) rest (pos + 1) segStart ((2, pos, pos + adv) :: acc)
            else
              let adv := if rest.length + 1 ≥ 6 then 6 else 2
              sbScan (adv - 1) rest (pos + 1) (pos + adv) ((3, pos, pos + adv) :: acc)
          else
            if sbIsSimpleEscape (sbByte next) then
              sbScan 1 rest (pos + 1) segStart ((2, pos, pos + 2) :: acc)
            else
              let adv := if rest.length + 1 ≥ 2 then 2 else 1
              sbScan (adv - 1) rest (pos + 1) (pos + adv) ((3, pos, pos + adv) :: acc)
      else if b == 0x24 then
        match rest with
        | next :: _ =>
          if sbByte next == 0x7B then
            let acc' := sbPendingSegment pos segStart acc
            ⟨((5, pos, pos + 2) :: acc').reverse, pos, false⟩
          else if sbIsIdStart (sbByte next) then
            let acc' := sbPendingSegment pos segStart acc
            ⟨((6, pos, pos + 1) :: acc').reverse, pos, false⟩
          else
            sbScan 0 rest (pos + 1) segStart acc
        | [] =>
          sbScan 0 rest (pos + 1) segStart acc
      else
        sbScan 0 rest (pos + 1) segStart acc

/-- Entry point: scan a string body starting at position 0 of the input
    (the input begins just after the opening quote). -/
def sbScanBody (input : List Nat) : SBScanOutcome :=
  sbScan 0 input 0 0 []

end ParserProofs
