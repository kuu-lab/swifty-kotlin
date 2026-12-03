/-!
# General statement range scan (KUU-4789)

Models `splitTokensIntoStatements` in `BuildASTPhase+BodyParsing.swift`:
split a token stream into statement ranges at top-level semicolons and
newlines (unless the newline is a continuation boundary). Nested and
template content never splits; range order is preserved. Semicolons are
consumed as separators and never appear inside a range.

Token word encoding: `class + 256 * hasLeadingNewline + 512 * continuation`
(same encoding as the lambda-body scan in KUU-4761).
- class 0: other    1: `;`
- 4: `(`   5: `)`   6: `[`    7: `]`       8: `{`    9: `}`
- 10: templateExprStart   11: templateExprEnd
-/

namespace ParserProofs

structure SRState where
  groupStart : Nat
  /-- whether the current group has any tokens -/
  isOpen : Bool
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
  acc : List (Nat × Nat)
  deriving Repr

def SRState.isTop (st : SRState) : Bool :=
  st.paren == 0 && st.bracket == 0 && st.brace == 0 && st.template == 0

def srTrack (st : SRState) (cls : Nat) : SRState :=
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

/-- One scan step at 0-based index `idx`. -/
def srStep (st : SRState) (idx word : Nat) : SRState :=
  let cls := word % 256
  let hasNewline := (word / 256) % 2 == 1
  let continuation := (word / 512) % 2 == 1
  if st.isTop && cls == 1 then
    -- Semicolon separator: flush the open group; never included in a range.
    let flushed :=
      if st.isOpen then (st.groupStart, idx) :: st.acc else st.acc
    { st with groupStart := idx + 1, isOpen := false, acc := flushed }
  else
    -- Newline split: flush before this token when not a continuation.
    let st1 :=
      if st.isTop && hasNewline && st.isOpen && !continuation then
        { st with groupStart := idx, isOpen := false, acc := (st.groupStart, idx) :: st.acc }
      else st
    -- Every non-semicolon token joins the current group.
    { srTrack st1 cls with isOpen := true }

def srScanAux : List Nat → Nat → SRState → SRState
  | [], _, st => st
  | w :: rest, idx, st => srScanAux rest (idx + 1) (srStep st idx w)

/-- Entry point: scan encoded tokens, returning statement ranges in order as
    (start, endExclusive) pairs, both 0-based. -/
def srScan (tokens : List Nat) : List (Nat × Nat) :=
  let st := srScanAux tokens 0
    { groupStart := 0, isOpen := false, paren := 0, bracket := 0, brace := 0,
      template := 0, acc := [] }
  let final :=
    if st.isOpen then (st.groupStart, tokens.length) :: st.acc else st.acc
  final.reverse

end ParserProofs
