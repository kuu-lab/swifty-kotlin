/-
  TemplateScan.lean — Lean model of the brace-depth scan inside string template
  expressions (`scanTemplateExpression` in KotlinLexer+Strings.swift).

  Byte-level state machine walking the template body tracking `{`/`}` depth
  while skipping trivia (whitespace, line comments, nested block comments) and
  backticked identifiers.  Quotes and nested template starts are *pause*
  events: the scan stops there and the host lexer performs the recursive scan
  before resuming, so the model never needs string-internal rules.  A `}`
  inside a string, char literal, comment or backticked identifier can never be
  observed as a closing brace — the central property proved in the test module.

  Modes: 0 = normal, 1 = line comment, 2 = block comment, 3 = backtick.

  Event triples (type, start, end):
    1 openBrace / 2 midCloseBrace / 3 finalCloseBrace / 4 unterminated /
    5 stringNormal / 6 stringRaw / 7 charLiteral / 8 nestedTemplate
-/

namespace ParserProofs

inductive TSResult where
  | pause (depth : Nat) (events : List (Nat × Nat × Nat))
  | terminal (events : List (Nat × Nat × Nat))
  deriving Repr, DecidableEq

/-- The scan.  `tsScan mode bcDepth depth pos input acc` — structurally
    recursive on `input`; every call site consumes at least one byte or
    terminates.  Normal-mode byte dispatch is inlined in each branch so the
    recursion stays visibly structural. -/
def tsScan : Nat → Nat → Nat → Nat → List UInt8 → List (Nat × Nat × Nat) → TSResult
  -- normal mode, EOF
  | 0, _, _, pos, [], acc =>
      TSResult.terminal (acc.reverse ++ [(4, pos, pos)])
  -- normal mode, at least two lookahead bytes after the head
  | 0, bcDepth, depth, pos, b1 :: b2 :: b3 :: rest, acc =>
      if b1 == 0x2F && b2 == 0x2F then
        tsScan 1 bcDepth depth (pos + 2) (b3 :: rest) acc
      else if b1 == 0x2F && b2 == 0x2A then
        tsScan 2 1 depth (pos + 2) (b3 :: rest) acc
      else if b1 == 0x24 && b2 == 0x7B then
        TSResult.pause depth (acc.reverse ++ [(8, pos, pos + 2)])
      else if b1 == 0x22 && b2 == 0x22 && b3 == 0x22 then
        TSResult.pause depth (acc.reverse ++ [(6, pos, pos + 3)])
      else if b1 == 0x22 then
        TSResult.pause depth (acc.reverse ++ [(5, pos, pos + 1)])
      else if b1 == 0x27 then
        TSResult.pause depth (acc.reverse ++ [(7, pos, pos + 1)])
      else if b1 == 0x60 then
        tsScan 3 bcDepth depth (pos + 1) (b2 :: b3 :: rest) acc
      else if b1 == 0x7B then
        tsScan 0 bcDepth (depth + 1) (pos + 1) (b2 :: b3 :: rest) ((1, pos, pos + 1) :: acc)
      else if b1 == 0x7D then
        if depth == 1 then TSResult.terminal (acc.reverse ++ [(3, pos, pos + 1)])
        else tsScan 0 bcDepth (depth - 1) (pos + 1) (b2 :: b3 :: rest) ((2, pos, pos + 1) :: acc)
      else
        tsScan 0 bcDepth depth (pos + 1) (b2 :: b3 :: rest) acc
  -- normal mode, exactly one lookahead byte
  | 0, bcDepth, depth, pos, [b1, b2], acc =>
      if b1 == 0x2F && b2 == 0x2F then
        tsScan 1 bcDepth depth (pos + 2) [] acc
      else if b1 == 0x2F && b2 == 0x2A then
        tsScan 2 1 depth (pos + 2) [] acc
      else if b1 == 0x24 && b2 == 0x7B then
        TSResult.pause depth (acc.reverse ++ [(8, pos, pos + 2)])
      else if b1 == 0x22 then
        TSResult.pause depth (acc.reverse ++ [(5, pos, pos + 1)])
      else if b1 == 0x27 then
        TSResult.pause depth (acc.reverse ++ [(7, pos, pos + 1)])
      else if b1 == 0x60 then
        tsScan 3 bcDepth depth (pos + 1) [b2] acc
      else if b1 == 0x7B then
        tsScan 0 bcDepth (depth + 1) (pos + 1) [b2] ((1, pos, pos + 1) :: acc)
      else if b1 == 0x7D then
        if depth == 1 then TSResult.terminal (acc.reverse ++ [(3, pos, pos + 1)])
        else tsScan 0 bcDepth (depth - 1) (pos + 1) [b2] ((2, pos, pos + 1) :: acc)
      else
        tsScan 0 bcDepth depth (pos + 1) [b2] acc
  -- normal mode, last byte
  | 0, bcDepth, depth, pos, [b1], acc =>
      if b1 == 0x22 then
        TSResult.pause depth (acc.reverse ++ [(5, pos, pos + 1)])
      else if b1 == 0x27 then
        TSResult.pause depth (acc.reverse ++ [(7, pos, pos + 1)])
      else if b1 == 0x60 then
        tsScan 3 bcDepth depth (pos + 1) [] acc
      else if b1 == 0x7B then
        tsScan 0 bcDepth (depth + 1) (pos + 1) [] ((1, pos, pos + 1) :: acc)
      else if b1 == 0x7D then
        if depth == 1 then TSResult.terminal (acc.reverse ++ [(3, pos, pos + 1)])
        else tsScan 0 bcDepth (depth - 1) (pos + 1) [] ((2, pos, pos + 1) :: acc)
      else
        tsScan 0 bcDepth depth (pos + 1) [] acc
  -- line comment mode: runs until 0x0A (exclusive), then normal handles it
  | 1, _, _, pos, [], acc =>
      TSResult.terminal (acc.reverse ++ [(4, pos, pos)])
  | 1, bcDepth, depth, pos, b :: rest, acc =>
      if b == 0x0A then tsScan 0 bcDepth depth (pos + 1) rest acc
      else tsScan 1 bcDepth depth (pos + 1) rest acc
  -- block comment mode: bcDepth counts nested `/*`
  | 2, _, _, pos, [], acc =>
      TSResult.terminal (acc.reverse ++ [(4, pos, pos)])
  | 2, bcDepth, depth, pos, b1 :: b2 :: rest, acc =>
      if b1 == 0x2F && b2 == 0x2A then
        tsScan 2 (bcDepth + 1) depth (pos + 2) rest acc
      else if b1 == 0x2A && b2 == 0x2F then
        if bcDepth == 1 then tsScan 0 0 depth (pos + 2) rest acc
        else tsScan 2 (bcDepth - 1) depth (pos + 2) rest acc
      else
        tsScan 2 bcDepth depth (pos + 1) (b2 :: rest) acc
  | 2, bcDepth, depth, pos, [_], acc =>
      tsScan 2 bcDepth depth (pos + 1) [] acc
  -- backtick mode: runs to closing backtick (inclusive)
  | 3, _, _, pos, [], acc =>
      TSResult.terminal (acc.reverse ++ [(4, pos, pos)])
  | 3, bcDepth, depth, pos, b :: rest, acc =>
      if b == 0x60 then tsScan 0 bcDepth depth (pos + 1) rest acc
      else tsScan 3 bcDepth depth (pos + 1) rest acc
  -- unreachable mode fallback for totality
  | _, _, _, _, _, acc => TSResult.terminal acc.reverse

/-- Entry point: scan a template expression body starting at `pos` with brace
    depth `depth` (1 for a fresh template body). -/
def tsScanBody (input : List UInt8) (pos depth : Nat) : TSResult :=
  tsScan 0 0 depth pos input []

end ParserProofs
