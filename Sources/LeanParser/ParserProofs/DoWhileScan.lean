/-
KUU-4779: Lean port of `findDoWhileConditionKeyword` —
scanning a do-body region for the top-level `while` keyword.

Token classes (input encoding):
  0: other
  1: `while` keyword
  2: `<`          3: `>`
  4: `(`          5: `)`
  6: `[`          7: `]`
  8: `{`          9: `}`
 10: templateExprStart
 11: templateExprEnd

The scan mirrors Swift exactly: depth counters clamp at zero,
`angle` participates in the top-level test, `template` depth is
tested separately, and the very first token can never match
(`sawBodyToken` starts false).
-/
namespace ParserProofs

structure DWSState where
  angle : Nat
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
  sawBody : Bool
deriving Repr, DecidableEq

def DWSState.zero : DWSState := ⟨0, 0, 0, 0, 0, false⟩

def DWSState.track (state : DWSState) (cls : Nat) : DWSState :=
  match cls with
  | 2  => { state with angle := state.angle + 1 }
  | 3  => { state with angle := state.angle - 1 }
  | 4  => { state with paren := state.paren + 1 }
  | 5  => { state with paren := state.paren - 1 }
  | 6  => { state with bracket := state.bracket + 1 }
  | 7  => { state with bracket := state.bracket - 1 }
  | 8  => { state with brace := state.brace + 1 }
  | 9  => { state with brace := state.brace - 1 }
  | 10 => { state with template := state.template + 1 }
  | 11 => { state with template := state.template - 1 }
  | _  => state

def DWSState.atTopLevel (state : DWSState) : Bool :=
  state.angle == 0 && state.paren == 0 && state.bracket == 0 && state.brace == 0

/-- One scan step over the token array. Returns `some idx` when the
    top-level `while` is found at `idx`, `none` when the input ends. -/
def dwsScan (classes : Nat → Nat) (count : Nat) : Nat → DWSState → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, state, idx =>
    if idx >= count then none
    else
      let cls := classes idx
      if cls == 1 && state.atTopLevel && state.template == 0 && state.sawBody then
        some idx
      else
        dwsScan classes count fuel { (state.track cls) with sawBody := true } (idx + 1)

/-- Entry point: scan from `startIndex` with fresh depth. -/
def dwsFindWhile (classes : Nat → Nat) (count startIndex : Nat) : Option Nat :=
  dwsScan classes count (count + 1) DWSState.zero startIndex

end ParserProofs
