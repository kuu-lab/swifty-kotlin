import ParserProofs.FrontendExpressionsClosures

section

/-! ## AnonymousFunctionStart -/

namespace ParserProofs.Tests.AnonymousFunctionStart

open ParserProofs

def bit (n : Nat) : Nat := 2 ^ n
def funKeyword : Nat := bit 0
def lparen : Nat := bit 1
def rparen : Nat := bit 2
def lessThan : Nat := bit 5
def greaterThan : Nat := bit 6
def dot : Nat := bit 7
def identifier : Nat := bit 13

#eval afStartsAnonymousFunction [funKeyword, lparen] == true
#eval afStartsAnonymousFunction [funKeyword, identifier, lparen] == false
#eval afStartsAnonymousFunction [funKeyword, lessThan, identifier, greaterThan, lparen] == true
#eval afStartsAnonymousFunction [funKeyword, dot, lparen] == true
#eval afStartsAnonymousFunction [funKeyword, bit 11, lparen] == false
#eval afStartsAnonymousFunction [funKeyword, rparen, greaterThan, lparen] == false
#eval afStartsAnonymousFunction [identifier, lparen] == false
#eval afStartsAnonymousFunction [funKeyword, lparen, identifier, rparen, dot, lparen] == true
#eval afStartsAnonymousFunction [funKeyword, lparen, identifier, rparen, dot, identifier, lparen] == false
#eval afStartsAnonymousFunction [funKeyword, lessThan, identifier, greaterThan, lparen, identifier, rparen, bit 14, dot, identifier, lparen] == false

theorem generic_parameter_list_accepted :
    afStartsAnonymousFunction [funKeyword, lessThan, identifier, greaterThan, lparen] = true := by
  decide

theorem named_declaration_rejected :
    afStartsAnonymousFunction [funKeyword, identifier, lparen] = false := by
  decide

end ParserProofs.Tests.AnonymousFunctionStart

end

section

/-! ## ExpressionStart -/

namespace ParserProofs.Tests.ExpressionStart

open ParserProofs.ExpressionStart

example : canStartExpression .identifier = true := by decide
example : canStartExpression .intLiteral = true := by decide
example : canStartExpression .stringQuote = true := by decide
example : canStartExpression .ifKeyword = true := by decide
example : canStartExpression .declarationModifierKeyword = true := by decide
example : canStartExpression .softKeyword = true := by decide
example : canStartExpression .lParen = true := by decide
example : canStartExpression .minus = true := by decide
example : canStartExpression .doubleColon = true := by decide
example : canStartExpression .other = false := by decide
example : canStartExpression .eof = false := by decide

end ParserProofs.Tests.ExpressionStart

end

section

/-! ## InnermostExpr -/

namespace ParserProofs.Tests

open ParserProofs

def mk (s e id : Nat) : IEEntry := ⟨s, e, id⟩

-- single containing entry.
example : ieScan #[mk 10 20 1] 15 = some 1 := by decide

-- nested entries: innermost (narrowest) wins.
example : ieScan #[mk 10 40 1, mk 12 20 2] 15 = some 2 := by decide

-- outside all ranges: no result.
example : ieScan #[mk 10 20 1] 25 = none := by decide

-- endpoints are inclusive.
example : ieScan #[mk 10 20 1] 10 = some 1 := by decide
example : ieScan #[mk 10 20 1] 20 = some 1 := by decide

-- same-width overlap: smallest ID wins.
example : ieScan #[mk 10 20 5, mk 10 20 3] 15 = some 3 := by decide

-- zero-width entry matches its own position.
example : ieScan #[mk 10 10 1] 10 = some 1 := by decide
example : ieScan #[mk 10 10 1] 11 = none := by decide

-- entries starting after the offset are excluded.
example : ieScan #[mk 10 20 1, mk 30 40 2] 15 = some 1 := by decide

-- wide outer + narrow inner + non-containing middle.
example : ieScan #[mk 0 100 1, mk 10 20 2, mk 50 60 3] 15 = some 2 := by decide

-- empty index.
example : ieScan (#[] : Array IEEntry) 10 = none := by decide

-- scan matches spec on a wider instance.
example : ieScan #[mk 0 100 1, mk 5 50 2, mk 10 20 3, mk 10 20 4, mk 30 40 5] 15 =
    ieSpec [mk 0 100 1, mk 5 50 2, mk 10 20 3, mk 10 20 4, mk 30 40 5] 15 := by decide

-- and the spec itself picks the narrowest with smallest id.
example : ieSpec [mk 0 100 1, mk 5 50 2, mk 10 20 3, mk 10 20 4, mk 30 40 5] 15 = some 3 := by decide

end ParserProofs.Tests

end

section

/-! ## LabeledLambdaBinding -/

namespace ParserProofs.LabeledLambdaBinding

example : bindsToPostfix [.openBrace, .closeBrace, .postfixSuffix] := by decide
example : bindsToPostfix [.openBrace, .openBrace, .closeBrace, .closeBrace, .postfixSuffix] := by decide
example : bindsToPostfix [.openBrace, .closeBrace, .other] = false := by decide
example : bindsToPostfix [.openBrace, .openBrace, .closeBrace] = false := by decide
example : bindsToPostfix [.other, .closeBrace, .postfixSuffix] = false := by decide

end ParserProofs.LabeledLambdaBinding

end
