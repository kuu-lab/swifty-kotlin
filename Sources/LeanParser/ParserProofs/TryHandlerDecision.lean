/-!
# Try handler acceptance decision (KUU-4792)

Models the handler acceptance conditions of `parseTryExpression` in
`BuildASTPhase+ExpressionParserControlFlow.swift`: a `catch` or `finally`
keyword starts a handler only when the following token is not `@`. The `@`
exception exists because a labeled/annotated use of `catch` or `finally` as an
identifier (e.g. an annotation use-site on a declaration named `catch`) must
not be absorbed into the try expression, so the following expression or
declaration remains untouched.

Token classes:
- 0: other
- 1: `catch` keyword
- 2: `finally` keyword
- 3: `@` (at)

The decision is pure and total; the scan outcome also reports whether the
current token is a handler keyword at all, which drives the missing-handler
diagnostic (`KSWIFTK-PARSE-0016`) in the host.
-/

namespace ParserProofs

structure THOutcome where
  /-- The current token is `catch` or `finally`. -/
  isHandlerKeyword : Bool
  /-- The handler is accepted (keyword present and not followed by `@`). -/
  accepts : Bool
  deriving Repr, DecidableEq

/-- Core acceptance decision for a (current, next) token class pair. -/
def thDecide (cur next : Nat) : THOutcome :=
  let isHandler := cur == 1 || cur == 2
  { isHandlerKeyword := isHandler
    accepts := isHandler && next != 3 }

end ParserProofs
