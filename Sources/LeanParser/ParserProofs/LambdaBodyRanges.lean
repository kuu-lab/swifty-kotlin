/-!
# Lambda body statement range scan (KUU-4761)

Models `splitBlockTokensIntoStatementRanges` in
`BuildASTPhase+ExpressionParserBlocks.swift`: split a lambda/block token
stream into statement ranges at top-level semicolons and newlines, unless the
newline is a continuation boundary. Unpaired top-level `if`/`else` tracking
keeps `; else` and newline-before-`else` from splitting.

Token word encoding: `class + 256 * hasLeadingNewline + 512 * continuation`.
- class 0: other    1: `;`    2: `else`    3: `if`
- 4: `(`   5: `)`   6: `[`    7: `]`       8: `{`    9: `}`
- 10: templateExprStart   11: templateExprEnd

`continuation` is the host-oracle bit for `isContinuationBoundary` at this
token (itself Lean-backed); it is only consulted when the other split
preconditions hold.
-/

namespace ParserProofs

structure LBState where
  groupStart : Nat
  /-- lastTokenIndex + 1; 0 means no token seen yet. -/
  lastPlus : Nat
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
  ifCount : Nat
  /-- accumulated ranges, reversed, as (start, end) pairs -/
  acc : List (Nat × Nat)
  deriving Repr

def LBState.isTop (st : LBState) : Bool :=
  st.paren == 0 && st.bracket == 0 && st.brace == 0 && st.template == 0

def lbTrack (st : LBState) (cls : Nat) : LBState :=
  match cls with
  | 4 => { st with paren := st.paren + 1 }
  | 5 => { st with paren := st.paren - 1 }
  | 6 => { st with bracket := st.bracket + 1 }
  | 7 => { st with bracket := st.bracket - 1 }
  | 8 => { st with brace := st.brace + 1 }
  | 9 => { st with brace := st.brace - 1 }
  | 10 => { st with template := st.template + 1 }
  | 11 => { st with template := st.template - 1 }
  | _ => st

/-- One scan step. `idx` is the 0-based index of the current token, `word` its
    encoding, `nextCls` the class of the following token (0 at the end). -/
def lbStep (st : LBState) (idx word nextCls : Nat) : LBState :=
  let cls := word % 256
  let hasNewline := (word / 256) % 2 == 1
  let continuation := (word / 512) % 2 == 1
  if st.isTop && cls == 1 then
    -- Semicolon: split unless an unpaired-if `else` follows.
    if st.ifCount > 0 && nextCls == 2 then
      { lbTrack st cls with lastPlus := idx + 1 }
    else
      let flushed :=
        if st.lastPlus > st.groupStart then
          (st.groupStart, st.lastPlus) :: st.acc
        else st.acc
      { lbTrack st cls with
        groupStart := idx + 1
        ifCount := 0
        acc := flushed }
  else
    let st1 :=
      if st.isTop && hasNewline && st.lastPlus > st.groupStart
          && !(cls == 2 && st.ifCount > 0) && !continuation then
        { st with
          groupStart := idx
          ifCount := 0
          acc := (st.groupStart, st.lastPlus) :: st.acc }
      else st
    let st2 :=
      if st.isTop then
        if cls == 3 then { st1 with ifCount := st1.ifCount + 1 }
        else if cls == 2 then { st1 with ifCount := st1.ifCount - 1 }
        else st1
      else st1
    { lbTrack st2 cls with lastPlus := idx + 1 }

/-- Fold over the token list with index and lookahead. -/
def lbScanAux : List Nat → Nat → LBState → LBState
  | [], _, st => st
  | [w], idx, st => lbStep st idx w 0
  | w :: nxt :: rest, idx, st =>
    lbScanAux (nxt :: rest) (idx + 1) (lbStep st idx w (nxt % 256))

/-- Entry point: scan encoded tokens, returning statement ranges in order as
    (start, endExclusive) pairs, both 0-based. -/
def lbScan (tokens : List Nat) : List (Nat × Nat) :=
  let st := lbScanAux tokens 0
    { groupStart := 0, lastPlus := 0, paren := 0, bracket := 0, brace := 0,
      template := 0, ifCount := 0, acc := [] }
  let final :=
    if st.lastPlus > st.groupStart then
      (st.groupStart, st.lastPlus) :: st.acc
    else st.acc
  final.reverse

end ParserProofs
