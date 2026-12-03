/-!
# Object-literal property accessor start scan (KUU-4790)

Models `topLevelAccessorStartIndex` in
`BuildASTPhase+ExpressionParserObjectLiteralMembers.swift`: a forward search
for the first `get`/`set` soft keyword at bracket/brace/paren top level that
forms a real accessor header — followed by a balanced parameter list and an
`=` or `{` body start (or the end of input when incomplete headers are
allowed). A candidate directly preceded by a line-end continuation operator
or `!` is a use, not a declaration, and is skipped.

Token classes (word = class + 256 * isLineEndContinuationOperator):
- 0: other        1: `get`    2: `set`    5: `(`    6: `)`
- 7: `=`          8: `{`      9: `}`      10: `[`   11: `]`
- 12: `!`         13: templateExprStart   14: templateExprEnd
-/

namespace ParserProofs

structure OADepth where
  paren : Nat
  bracket : Nat
  brace : Nat
  deriving Repr, DecidableEq

def OADepth.isTop (d : OADepth) : Bool :=
  d.paren == 0 && d.bracket == 0 && d.brace == 0

def OADepth.track (d : OADepth) (c : Nat) : OADepth :=
  match c % 256 with
  | 5 => { d with paren := d.paren + 1 }
  | 6 => { d with paren := d.paren - 1 }
  | 8 => { d with brace := d.brace + 1 }
  | 9 => { d with brace := d.brace - 1 }
  | 10 => { d with bracket := d.bracket + 1 }
  | 11 => { d with bracket := d.bracket - 1 }
  | _ => d

/-- Skip a balanced parenthesised group starting after the opening `(`.
    Returns the remaining tokens after the matching `)`. -/
def oaSkipParens : Nat → List Nat → Option (List Nat)
  | _, [] => none
  | depth, c :: rest =>
    match c % 256 with
    | 5 => oaSkipParens (depth + 1) rest
    | 6 => if depth == 1 then some rest else oaSkipParens (depth - 1) rest
    | _ => oaSkipParens depth rest

/-- Forward search. `idx` is the absolute index of the head token; candidates
    count only at or after `startIdx`. `prev` is the encoded word of the
    previous token (0 at the start). -/
def oaScanAux : List Nat → Nat → Nat → OADepth → Nat → Bool → Nat
  | [], _, _, _, _, _ => 0
  | c :: rest, idx, startIdx, depth, prev, allowIncomplete =>
    let cls := c % 256
    let isCandidate :=
      idx >= startIdx && (cls == 1 || cls == 2) && depth.isTop &&
      -- Preceded by a continuation operator or `!`: a use, not a declaration.
      !(prev / 256 == 1 || (prev % 256) == 12)
    if isCandidate then
      match rest with
      | nxt :: afterOpen =>
        if (nxt % 256) == 5 then
          match oaSkipParens 1 afterOpen with
          | none =>
            -- Unbalanced parens: the candidate fails, keep searching.
            oaScanAux rest (idx + 1) startIdx (depth.track c) c allowIncomplete
          | some afterClose =>
            match afterClose with
            | [] =>
              if allowIncomplete then idx
              else oaScanAux rest (idx + 1) startIdx (depth.track c) c allowIncomplete
            | body :: _ =>
              if (body % 256) == 7 || (body % 256) == 8 then idx
              else oaScanAux rest (idx + 1) startIdx (depth.track c) c allowIncomplete
        else
          oaScanAux rest (idx + 1) startIdx (depth.track c) c allowIncomplete
      | [] =>
        oaScanAux rest (idx + 1) startIdx (depth.track c) c allowIncomplete
    else
      oaScanAux rest (idx + 1) startIdx (depth.track c) c allowIncomplete

/-- Entry point: scan encoded tokens from index 1 (1-based result),
    accepting candidates at or after `startIdx` (1-based). Returns the
    1-based accessor index or 0. -/
def oaScan (tokens : List Nat) (startIdx : Nat) (allowIncomplete : Bool) : Nat :=
  oaScanAux tokens 1 startIdx ⟨0, 0, 0⟩ 0 allowIncomplete

end ParserProofs
