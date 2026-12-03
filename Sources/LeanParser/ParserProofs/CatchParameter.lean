/-
  CatchParameter.lean — Lean model of `parseCatchParameter`'s boundary decisions
  (BuildASTPhase+ExpressionParserControlFlow.swift).

  The scan classifies the token region after `catch` into boundaries: leading
  annotations (width oracle from the host annotation parser), the parameter
  name, the `:` and type reference (host-parsed, width oracle), and the final
  paren-depth skip that always consumes to the matching close paren.
  Diagnostics decisions (which of the three PARSE-0028/0020 diagnostics fire)
  are part of the model; their ranges are computed by the host replay.

  Token classes: 0 other, 1 lParen, 2 rParen, 3 at, 4 colon, 5 identifier.
-/

namespace ParserProofs

structure CPInput where
  tokens : List Nat
  annotationWidth : Nat
  typeWidth : Nat      -- tokens actually consumed by the host type parse
  typeSuccess : Bool   -- whether the host type parse produced a type
  deriving Repr

structure CPOutcome where
  hasOpenParen : Bool
  namePresent : Bool
  colonPresent : Bool
  diagDeclare : Bool   -- "Expected exception variable declaration (after 'catch')"
  diagExpectColon : Bool  -- "Expected ':' and exception type after catch parameter name."
  diagExpectType : Bool   -- "Expected type after ':'."
  diagExpectClose : Bool  -- "Expected ')' after catch parameter."
  consumed : Nat       -- total tokens consumed including the final paren skip
  deriving Repr, DecidableEq

/-- The closing-paren skip: consume with depth tracking until depth zero. -/
def cpSkipParens : Nat → List Nat → Nat → Nat
  | _, [], acc => acc
  | depth, t :: rest, acc =>
    let depth' := if t == 1 then depth + 1 else if t == 2 then depth - 1 else depth
    if depth' == 0 then acc + 1
    else cpSkipParens depth' rest (acc + 1)

def catchParamScan (input : CPInput) : CPOutcome :=
  let toks := input.tokens
  match toks with
  | t :: _ =>
    if t != 1 then
      { hasOpenParen := false, namePresent := false, colonPresent := false,
        diagDeclare := true, diagExpectColon := false, diagExpectType := false,
        diagExpectClose := false, consumed := 0 }
    else
      let afterAnnot := 1 + input.annotationWidth
      let nameTok := toks[afterAnnot]?.getD 0
      let namePresent := nameTok == 5
      let afterName := if namePresent then afterAnnot + 1 else afterAnnot
      let colonTok := if namePresent then toks[afterName]?.getD 0 else 0
      let colonPresent := namePresent && colonTok == 4
      let typeEnd :=
        if colonPresent then afterName + 1 + input.typeWidth
        else afterName
      let closeTok := toks[typeEnd]?.getD 0
      let expectClose := closeTok != 2
      let rest := toks.drop typeEnd
      let consumed := typeEnd + cpSkipParens 1 rest 0
      { hasOpenParen := true,
        namePresent,
        colonPresent,
        diagDeclare := !namePresent,
        diagExpectColon := namePresent && !colonPresent,
        diagExpectType := colonPresent && !input.typeSuccess,
        diagExpectClose := expectClose,
        consumed }
  | [] =>
    { hasOpenParen := false, namePresent := false, colonPresent := false,
      diagDeclare := true, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 0 }

end ParserProofs
