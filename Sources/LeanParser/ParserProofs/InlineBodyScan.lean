/-
KUU-4832: Lean port of `consumeInlineBody` — scanning the inline
(non-block) body of a control-flow statement in the CST parser.

Per-token input word packing:
  bits 0-3: depth class (0 none, 1 `(`, 2 `)`, 3 `[`, 4 `]`, 5 `{`, 6 `}`,
            7 templateExprStart, 8 templateExprEnd)
  bit 4:  `else` keyword
  bit 5:  `catch`/`finally` keyword
  bit 6:  `,` comma
  bit 7:  `;` semicolon
  bit 8:  shouldStop oracle
  bit 9:  leading newline
  bit 10: split oracle (shouldSplitStatementOnNewline)
  bit 11: symbol continuation oracle (is symbol && continuesExpressionBeforeNewline)
  bit 12: anonymous-function-start oracle at this position
  bit 13: context-clause-tail oracle (fixed-point input)
  bit 14: pending-infix oracle (fixed-point input)

`return` and `break` are equivalent in the source loop because the scan
loop is the final statement of `consumeInlineBody`, so the result is a
single consumed count.

Depth mirrors the CST BracketDepth: `isTopLevel` is paren/bracket/brace
all zero (angle excluded, template tracked separately).
-/
namespace ParserProofs

structure IBSState where
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
  nonEmpty : Bool
deriving Repr, DecidableEq

def IBSState.zero : IBSState := ⟨0, 0, 0, 0, false⟩

def IBSState.atTopLevel (s : IBSState) : Bool :=
  s.paren == 0 && s.bracket == 0 && s.brace == 0

def IBSState.track (s : IBSState) (cls : Nat) : IBSState :=
  match cls with
  | 1 => { s with paren := s.paren + 1 }
  | 2 => { s with paren := s.paren - 1 }
  | 3 => { s with bracket := s.bracket + 1 }
  | 4 => { s with bracket := s.bracket - 1 }
  | 5 => { s with brace := s.brace + 1 }
  | 6 => { s with brace := s.brace - 1 }
  | 7 => { s with template := s.template + 1 }
  | 8 => { s with template := s.template - 1 }
  | _ => s

def ibsCls (w : Nat) : Nat := w % 16
def ibsElse (w : Nat) : Bool := (w / 16) % 2 == 1
def ibsCF (w : Nat) : Bool := (w / 32) % 2 == 1
def ibsComma (w : Nat) : Bool := (w / 64) % 2 == 1
def ibsSemi (w : Nat) : Bool := (w / 128) % 2 == 1
def ibsStop (w : Nat) : Bool := (w / 256) % 2 == 1
def ibsNewline (w : Nat) : Bool := (w / 512) % 2 == 1
def ibsSplit (w : Nat) : Bool := (w / 1024) % 2 == 1
def ibsContSym (w : Nat) : Bool := (w / 2048) % 2 == 1
def ibsAnonFun (w : Nat) : Bool := (w / 4096) % 2 == 1
def ibsCtxClause (w : Nat) : Bool := (w / 8192) % 2 == 1
def ibsPendInfix (w : Nat) : Bool := (w / 16384) % 2 == 1

/-- Loop parameters (fixed per invocation). -/
structure IBSParams where
  inBlock : Bool
  stopElse : Bool
  stopCF : Bool
  stopComma : Bool

/-- One scan step: mirrors the loop iteration order exactly. -/
def ibsScanList (params : IBSParams) (words : List Nat) : List Nat → IBSState → Nat → Nat
  | [], _, acc => acc
  | w :: rest, state, acc =>
    if (state.atTopLevel && state.template == 0) && ibsStop w then acc
    else if params.stopElse && (state.atTopLevel && state.template == 0) && ibsElse w then acc
    else if params.stopComma && (state.atTopLevel && state.template == 0) && ibsComma w then acc
    else if params.stopCF && (state.atTopLevel && state.template == 0) && ibsCF w then acc
    else if params.inBlock && state.nonEmpty && (state.atTopLevel && state.template == 0) && ibsNewline w && ibsSplit w
        && !(ibsCtxClause w && ibsAnonFun w) then acc
    else
      let state' := { (state.track (ibsCls w)) with nonEmpty := true }
      if ibsSemi w && (state.atTopLevel && state.template == 0) then acc + 1
      else
        match rest with
        | [] => acc + 1
        | next :: _ =>
          if !params.inBlock && ibsNewline next then
            if !state'.atTopLevel || state'.template > 0 then
              ibsScanList params words rest state' (acc + 1)
            else if ibsContSym next then
              ibsScanList params words rest state' (acc + 1)
            else if ibsPendInfix next then
              ibsScanList params words rest state' (acc + 1)
            else acc + 1
          else
            ibsScanList params words rest state' (acc + 1)

/-- Entry point. -/
def ibsScan (params : IBSParams) (words : List Nat) : Nat :=
  ibsScanList params words words IBSState.zero 0

end ParserProofs
