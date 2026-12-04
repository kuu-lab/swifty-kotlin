/-!
# Explicit type-arguments scan in expressions (KUU-4787)

Models `tryParseExplicitTypeArgs()` in
`BuildASTPhase+ExpressionParserTypeRefs.swift`: after `<`, type references
separated by commas up to the closing `>`. A trailing comma is accepted
(`foo<T,>`), an empty list (`<>`) is rejected, and any failure (EOF,
missing comma, failed type parse) rolls the whole parse back.

Type parsing stays in Swift: the host precomputes, for every token position,
the width a type reference parse would consume there (0 = parse failure),
and the scan consults that oracle.

Input per token: `(class, typeWidth)` with classes
0 = other, 1 = `<`, 2 = `>`, 3 = `,`.
-/

namespace ParserProofs

inductive ETResult where
  | failure
  | success (consumed : Nat) (typePositions : List Nat)
  deriving Repr, DecidableEq

/-- Scan loop after the opening `<`. `cur` is scan-relative; `typePositions`
    accumulates (in reverse) the positions where type parses start. `fuel`
    bounds the iteration; the host passes the token count, which always
    suffices because each iteration consumes at least one token. -/
def etLoop : Nat → List (Nat × Nat) → Nat → Nat → List Nat → ETResult
  | 0, _, _, _, _ => .failure
  | _, [], _, _, _ => .failure
  | fuel + 1, (c, w) :: rest, cur, refs, acc =>
    if c == 2 then
      -- `>`: empty list rejected, otherwise consume and finish.
      if refs == 0 then .failure
      else .success (cur + 1) acc.reverse
    else if refs > 0 && c != 3 then
      -- After at least one type, only `,` or `>` may follow.
      .failure
    else if refs > 0 then
      -- Comma consumed: trailing comma before `>` is accepted.
      match rest with
      | [] => .failure
      | (c2, w2) :: rest2 =>
        if c2 == 2 then .success (cur + 2) acc.reverse
        else
          -- type parse at cur+1 (the token right after the comma)
          if w2 == 0 then .failure
          else etLoop fuel (rest2.drop (w2 - 1)) (cur + 1 + w2) (refs + 1) ((cur + 1) :: acc)
    else
      -- First type parse at cur.
      if w == 0 then .failure
      else etLoop fuel (rest.drop (w - 1)) (cur + w) 1 (cur :: acc)

/-- Entry: input starts at the `<` position. -/
def etScan (tokens : List (Nat × Nat)) : ETResult :=
  match tokens with
  | (1, _) :: rest => etLoop rest.length rest 1 0 []
  | _ => .failure

end ParserProofs
