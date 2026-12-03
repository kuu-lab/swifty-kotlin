set_option warningAsError true

namespace ParserProofs.ExpressionStart

inductive InputToken where
  | identifier | intLiteral | longLiteral | uintLiteral | ulongLiteral | floatLiteral | doubleLiteral
  | charLiteral | stringQuote | rawStringQuote | multiDollarStringQuote | multiDollarRawStringQuote
  | trueKeyword | falseKeyword | nullKeyword | ifKeyword | whenKeyword | tryKeyword | throwKeyword
  | returnKeyword | forKeyword | whileKeyword | doKeyword | superKeyword | thisKeyword | objectKeyword
  | declarationModifierKeyword | softKeyword
  | lParen | lBrace | lBracket | minus | plus | bang | doubleColon
  | other | eof
  deriving DecidableEq

def inputFromCode : Nat → InputToken
  | 1 => .identifier | 2 => .intLiteral | 3 => .longLiteral | 4 => .uintLiteral
  | 5 => .ulongLiteral | 6 => .floatLiteral | 7 => .doubleLiteral | 8 => .charLiteral
  | 9 => .stringQuote | 10 => .rawStringQuote | 11 => .multiDollarStringQuote
  | 12 => .multiDollarRawStringQuote | 13 => .trueKeyword | 14 => .falseKeyword
  | 15 => .nullKeyword | 16 => .ifKeyword | 17 => .whenKeyword | 18 => .tryKeyword
  | 19 => .throwKeyword | 20 => .returnKeyword | 21 => .forKeyword | 22 => .whileKeyword
  | 23 => .doKeyword | 24 => .superKeyword | 25 => .thisKeyword | 26 => .objectKeyword
  | 27 => .declarationModifierKeyword | 28 => .softKeyword | 29 => .lParen | 30 => .lBrace
  | 31 => .lBracket | 32 => .minus | 33 => .plus | 34 => .bang | 35 => .doubleColon
  | 36 => .eof | _ => .other

def canStartExpression : InputToken → Bool
  | .identifier | .intLiteral | .longLiteral | .uintLiteral | .ulongLiteral | .floatLiteral
  | .doubleLiteral | .charLiteral | .stringQuote | .rawStringQuote | .multiDollarStringQuote
  | .multiDollarRawStringQuote | .trueKeyword | .falseKeyword | .nullKeyword | .ifKeyword
  | .whenKeyword | .tryKeyword | .throwKeyword | .returnKeyword | .forKeyword | .whileKeyword
  | .doKeyword | .superKeyword | .thisKeyword | .objectKeyword | .declarationModifierKeyword
  | .softKeyword | .lParen | .lBrace | .lBracket | .minus | .plus | .bang | .doubleColon => true
  | _ => false

theorem acceptedSetMatchesLegacy :
    [InputToken.identifier, .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .floatLiteral,
     .doubleLiteral, .charLiteral, .stringQuote, .rawStringQuote, .multiDollarStringQuote,
     .multiDollarRawStringQuote, .trueKeyword, .falseKeyword, .nullKeyword, .ifKeyword,
     .whenKeyword, .tryKeyword, .throwKeyword, .returnKeyword, .forKeyword, .whileKeyword,
     .doKeyword, .superKeyword, .thisKeyword, .objectKeyword, .declarationModifierKeyword,
     .softKeyword, .lParen, .lBrace, .lBracket, .minus, .plus, .bang, .doubleColon].all canStartExpression = true := by
  native_decide

theorem nonExpressionTokensStop :
    canStartExpression .other = false ∧ canStartExpression .eof = false := by
  exact ⟨rfl, rfl⟩

end ParserProofs.ExpressionStart
