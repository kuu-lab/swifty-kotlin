/-!
# Statement continuation boundary decision (KUU-4772)

Models the combination logic of `isContinuationBoundary` in
`BuildASTPhase+BodyParsing.swift`: whether a statement group ending at a
newline must merge with the next line. Expensive context-dependent sub-checks
(pending infix operator, control-flow condition, unattached annotation,
anonymous-function continuation, newline-continuation classification,
declaration assignment, trailing lambda) are supplied as oracle bits; the
label/annotation boundary patterns, the unclosed-delimiter depth scan, the
do-while prefix scan, and the branch ordering/short-circuit structure are
decided here.

Token classes:
- 0: other        1: `@`      2: `for`    3: `while`   4: `do`
- 5: `(`          6: `,`      7: `)`      8: `]`       9: `{`
- 10: `=`         11: labelName token        12: binary operator (except `>`)
- 13: `>`         14: `fun`   15: declaration modifier keyword
- 16: `[`         17: templateExprStart      18: templateExprEnd
- 19: `}`

Each token word is `class + 256 * isBinaryOperator` — the binary-operator flag
is separate because `=`/`.`/`->`/keywords like `catch` count as line-end
continuation operators while carrying their own class meaning elsewhere.

Oracle bits (LSB first):
- 0: endsWithPendingInfixOperator
- 1: endsWithControlFlowCondition
- 2: endsWithUnattachedAnnotation
- 3: isContextualAnonymousFunctionContinuation
- 4: retired (formerly isDoWhileExpressionPrefix; now scanned from token classes)
- 5: continuesExpressionBeforeNewline(nextFirst)
- 6: isDeclarationAssignmentContinuation
- 7: canAcceptTrailingLambda
- 8: allowsContextualAnonymousFunctionContinuation (host parameter)
-/

namespace ParserProofs

/-- Depth scan for unclosed statement delimiters: paren/bracket/brace/template
    (angle deliberately ignored, matching the host). -/
def cbUnclosedAux : List Nat → Nat → Nat → Nat → Nat → Bool
  | [], p, b, br, t => p > 0 || b > 0 || br > 0 || t > 0
  | c :: rest, p, b, br, t =>
    match c % 256 with
    | 5 => cbUnclosedAux rest (p + 1) b br t
    | 7 => cbUnclosedAux rest (p - 1) b br t
    | 16 => cbUnclosedAux rest p (b + 1) br t
    | 8 => cbUnclosedAux rest p (b - 1) br t
    | 9 => cbUnclosedAux rest p b (br + 1) t
    | 19 => cbUnclosedAux rest p b (br - 1) t
    | 17 => cbUnclosedAux rest p b br (t + 1)
    | 18 => cbUnclosedAux rest p b br (t - 1)
    | _ => cbUnclosedAux rest p b br t

def cbHasUnclosedDelimiter (prevClasses : List Nat) : Bool :=
  cbUnclosedAux prevClasses 0 0 0 0

def cbBit (oracle : Nat) (n : Nat) : Bool :=
  (oracle / (2 ^ n)) % 2 == 1

/-- Line-end continuation: the last token is a binary operator other than
    `>` (unless it is part of a trailing `@label` reference), or `(` / `,`. -/
def cbLineEndContinues (prevLast prevPrev : Nat) : Bool :=
  let lastClass := prevLast % 256
  let lastIsBinop := prevLast / 256 == 1
  let endsWithLabelRef := lastClass == 11 && (prevPrev % 256) == 1
  (!endsWithLabelRef && lastIsBinop && lastClass != 13) || lastClass == 5 || lastClass == 6

/-- Whether the previous statement prefix is zero or more `label@` pairs
    followed by `do`. Token words carry operator flags in their high bits, so
    only the low byte is compared here. -/
def cbIsDoWhileExpressionPrefix : List Nat → Bool
  | [] => false
  | first :: rest =>
    if first % 256 == 4 then
      true
    else if first % 256 == 11 then
      match rest with
      | atToken :: afterAt => atToken % 256 == 1 && cbIsDoWhileExpressionPrefix afterAt
      | [] => false
    else
      false

/-- The boundary combination. `prevLast`/`prevPrev` are the classes of the
    last two previous-group tokens (0 when absent); `nextFirst`/`nextSecond`
    the first two next-line tokens (0 when absent). -/
def cbDecide (prevClasses : List Nat) (prevLast prevPrev nextFirst nextSecond oracle : Nat) : Bool :=
  -- 1. `@label` followed by a loop keyword continues.
  if (prevLast % 256) == 1 && (prevPrev % 256) == 11 && (nextFirst == 2 || nextFirst == 3 || nextFirst == 4) then
    true
  -- 2. Line-end continuation tokens: binary operators except `>`, `(`,
  -- and `,`. Token words carry the operator flag in the high bits.
  else if cbLineEndContinues prevLast prevPrev then
    true
  -- 3. Unclosed delimiters force a merge.
  else if cbHasUnclosedDelimiter prevClasses then
    true
  -- 4. Host-context oracle continuations.
  else if cbBit oracle 0 || cbBit oracle 1 || cbBit oracle 2 then
    true
  -- 5. No next token: no continuation.
  else if nextFirst == 0 then
    false
  -- 6. Contextual anonymous function after `)`.
  else if cbBit oracle 8 && (prevLast % 256) == 7 && (nextFirst == 14 || nextFirst == 15) && cbBit oracle 3 then
    true
  -- 7. do-while prefix.
  else if nextFirst == 3 && cbIsDoWhileExpressionPrefix prevClasses then
    true
  -- 8. A label starting the next line is a hard boundary.
  else if (nextFirst % 256) == 11 && nextSecond == 1 then
    false
  -- 9. Next-line continuation tokens.
  else if cbBit oracle 5 || nextFirst == 6 || nextFirst == 7 || nextFirst == 8 then
    true
  -- 10. Declaration assignment continuation.
  else if (nextFirst % 256) == 10 && cbBit oracle 6 then
    true
  -- 11. Trailing lambda.
  else if nextFirst == 9 && cbBit oracle 7 then
    true
  else
    false

end ParserProofs
