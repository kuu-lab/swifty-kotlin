import ParserProofs.FrontendExpressionsClosures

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
