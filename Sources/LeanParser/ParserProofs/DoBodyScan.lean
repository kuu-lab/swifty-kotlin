/-
KUU-4834: Lean port of the brace-less `do` body scan in
`appendDoWhileBody` — how many tokens the body consumes before
stopping at a top-level `while`, a statement boundary, or EOF.

Per-token input word packing:
  bits 0-2: depth class (0 none, 1 `(`, 2 `)`, 3 `[`, 4 `]`, 5 `{`, 6 `}`)
  bit 3: `while` keyword
  bit 4: `;` semicolon
  bit 5: shouldStop oracle (shouldStopStatementBefore)
  bit 6: leading newline
  bit 7: split oracle (shouldSplitStatementOnNewline)

Depth state mirrors the CST BracketDepth as used by this loop:
`isTopLevel` is paren == 0 && bracket == 0 && brace == 0.
-/
namespace ParserProofs

structure DBSState where
  paren : Nat
  bracket : Nat
  brace : Nat
  nonEmpty : Bool
deriving Repr, DecidableEq

def DBSState.zero : DBSState := ⟨0, 0, 0, false⟩

def DBSState.atTopLevel (s : DBSState) : Bool :=
  s.paren == 0 && s.bracket == 0 && s.brace == 0

def DBSState.track (s : DBSState) (cls : Nat) : DBSState :=
  match cls with
  | 1 => { s with paren := s.paren + 1 }
  | 2 => { s with paren := s.paren - 1 }
  | 3 => { s with bracket := s.bracket + 1 }
  | 4 => { s with bracket := s.bracket - 1 }
  | 5 => { s with brace := s.brace + 1 }
  | 6 => { s with brace := s.brace - 1 }
  | _ => s

def dbsCls (w : Nat) : Nat := w % 8
def dbsWhile (w : Nat) : Bool := (w / 8) % 2 == 1
def dbsSemi (w : Nat) : Bool := (w / 16) % 2 == 1
def dbsStop (w : Nat) : Bool := (w / 32) % 2 == 1
def dbsNewline (w : Nat) : Bool := (w / 64) % 2 == 1
def dbsSplit (w : Nat) : Bool := (w / 128) % 2 == 1

/-- Scan over the remaining token words. `acc` is the number of tokens
    consumed so far; returns the total consumed when the loop stops. -/
def dbsScanList : List Nat → DBSState → Nat → Nat
  | [], _, acc => acc
  | w :: rest, state, acc =>
    if state.atTopLevel && state.nonEmpty && dbsWhile w then acc
    else if dbsStop w then acc
    else if state.atTopLevel && state.nonEmpty && dbsNewline w && dbsSplit w then acc
    else if dbsSemi w && state.atTopLevel then acc + 1
    else dbsScanList rest { (state.track (dbsCls w)) with nonEmpty := true } (acc + 1)

/-- Entry point: scan a body region and return tokens consumed. -/
def dbsScanBody (words : List Nat) : Nat :=
  dbsScanList words DBSState.zero 0

/-- The scan never consumes more tokens than the input provides. -/
theorem dbsScanList_bounded (l : List Nat) (state : DBSState) (acc : Nat) :
    dbsScanList l state acc ≤ acc + l.length := by
  induction l generalizing state acc with
  | nil => simp [dbsScanList]
  | cons w rest ih =>
    unfold dbsScanList
    have hlen : (w :: rest).length = rest.length + 1 := rfl
    split
    · omega
    · split
      · omega
      · split
        · omega
        · split
          · omega
          · have h := ih { (state.track (dbsCls w)) with nonEmpty := true } (acc + 1)
            omega

theorem dbsScanBody_bounded (words : List Nat) :
    dbsScanBody words ≤ words.length := by
  have h := dbsScanList_bounded words DBSState.zero 0
  simpa using h

end ParserProofs
