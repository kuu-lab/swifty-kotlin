/-!
# Context function type parameter scan (KUU-4788)

Models the scanning structure of `parseContextFunctionTypeParams` in
`TypeRefParserCore.swift`: after `context (`, commas at paren-depth 1 and
bracket/brace/paren top level separate the parameter segments, and the
paren-depth-zero close `)` ends the scan. Whether each segment is a valid
type (parsed exactly covering the segment) stays in Swift — the scan decides
only the structural boundaries and the close position.

Token classes:
- 0: other    1: `context` soft keyword    2: `(`    3: `)`    4: `,`
- 5: `[`    6: `]`    7: `{`    8: `}`
- 9: templateExprStart   10: templateExprEnd

Output: the list of comma boundary positions (0-based scan indices) plus the
close position; failure when the input ends first or the shape is wrong.
-/

namespace ParserProofs

structure CPState2 where
  depth : Nat
  parenB : Nat
  bracket : Nat
  brace : Nat
  /-- comma boundary positions, reversed -/
  commas : List Nat
  /-- scan index of the current segment start -/
  segStart : Nat
  deriving Repr

def CPState2.bracketTop (st : CPState2) : Bool :=
  st.parenB == 0 && st.bracket == 0 && st.brace == 0

/-- Bracket depth tracking, applied only at paren-depth 1 like the host. -/
def cpTrack (st : CPState2) (cls : Nat) : CPState2 :=
  match cls with
  | 2 => { st with parenB := st.parenB + 1 }
  | 3 => { st with parenB := st.parenB - 1 }
  | 5 => { st with bracket := st.bracket + 1 }
  | 6 => { st with bracket := st.bracket - 1 }
  | 7 => { st with brace := st.brace + 1 }
  | 8 => { st with brace := st.brace - 1 }
  | _ => st

inductive CPResult where
  | failure
  | success (commas : List Nat) (closeIdx : Nat)
  deriving Repr, DecidableEq

/-- Forward scan starting after `context (`. `idx` is the scan index of the
    head token. -/
def cpScanAux : List Nat → Nat → CPState2 → CPResult
  | [], _, _ => .failure
  | c :: rest, idx, st =>
    if c == 2 then
      -- `(` increments depth and is never bracket-tracked (the new depth
      -- exceeds 1 before the host's track step).
      cpScanAux rest (idx + 1) { st with depth := st.depth + 1 }
    else if c == 3 then
      let depth' := st.depth - 1
      if depth' == 0 then
        -- Close paren: final segment must be non-empty.
        if st.segStart < idx then
          .success st.commas.reverse idx
        else .failure
      else
        -- The host bracket-tracks `)` only when the new depth is 1.
        let st' := if depth' == 1 then cpTrack { st with depth := depth' } 3
                   else { st with depth := depth' }
        cpScanAux rest (idx + 1) st'
    else if c == 4 && st.depth == 1 && st.bracketTop then
      -- Segment boundary: must be non-empty.
      if st.segStart < idx then
        cpScanAux rest (idx + 1) { st with commas := idx :: st.commas, segStart := idx + 1 }
      else .failure
    else
      let st' := if st.depth == 1 then cpTrack st c else st
      cpScanAux rest (idx + 1) st'

/-- Entry point over the full classified token list starting at the
    `context` keyword position (scan indices are list positions). -/
def cpScan (tokens : List Nat) : CPResult :=
  match tokens with
  | 1 :: 2 :: rest =>
    cpScanAux rest 2 { depth := 1, parenB := 0, bracket := 0, brace := 0,
                       commas := [], segStart := 2 }
  | _ => .failure

end ParserProofs
