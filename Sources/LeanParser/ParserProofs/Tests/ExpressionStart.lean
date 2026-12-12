import ParserProofs.FrontendExpressionsClosures

namespace ParserProofs.Tests.ExpressionStart

open ParserProofs.ExpressionStart

example : canStartExpression .identifier = true := by native_decide
example : canStartExpression .intLiteral = true := by native_decide
example : canStartExpression .stringQuote = true := by native_decide
example : canStartExpression .ifKeyword = true := by native_decide
example : canStartExpression .declarationModifierKeyword = true := by native_decide
example : canStartExpression .softKeyword = true := by native_decide
example : canStartExpression .lParen = true := by native_decide
example : canStartExpression .minus = true := by native_decide
example : canStartExpression .doubleColon = true := by native_decide
example : canStartExpression .other = false := by native_decide
example : canStartExpression .eof = false := by native_decide

end ParserProofs.Tests.ExpressionStart
