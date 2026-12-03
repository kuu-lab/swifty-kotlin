/-
  BlockCommentScan.lean — Lean model of nested block comment termination
  scanning (`consumeBlockCommentTrivia` in KotlinLexer.swift).

  The scan starts just after the opening `/*` with depth 1 and walks the byte
  list: nested `/*` increments the depth, `*/` decrements it, and the scan
  stops exactly after the first `*/` that brings the depth to zero.  If the
  input ends first the comment is unterminated and the scan consumes every
  byte.  Structurally recursive on the input list, so termination is trivial.

  Result: consumed byte count (relative to the scan start) and whether the
  comment was terminated.
-/

namespace ParserProofs

structure BCOutcome where
  terminated : Bool
  consumed : Nat
  deriving Repr, DecidableEq

/-- `bcScan depth input acc` — `acc` counts bytes consumed so far. -/
def bcScan : Nat → List UInt8 → Nat → BCOutcome
  | _, [], acc => ⟨false, acc⟩
  | depth, b1 :: b2 :: rest, acc =>
      if b1 == 0x2F && b2 == 0x2A then
        bcScan (depth + 1) rest (acc + 2)
      else if b1 == 0x2A && b2 == 0x2F then
        if depth == 1 then ⟨true, acc + 2⟩
        else bcScan (depth - 1) rest (acc + 2)
      else
        bcScan depth (b2 :: rest) (acc + 1)
  | depth, [_], acc =>
      bcScan depth [] (acc + 1)

/-- Entry point: scan a block comment body starting just after the opening
    `/*` (depth 1). -/
def bcScanBody (input : List UInt8) : BCOutcome :=
  bcScan 1 input 0

end ParserProofs
