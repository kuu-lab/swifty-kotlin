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

namespace ParserProofs.LabeledLambdaBinding

example : bindsToPostfix [.openBrace, .closeBrace, .postfixSuffix] := by decide
example : bindsToPostfix [.openBrace, .openBrace, .closeBrace, .closeBrace, .postfixSuffix] := by decide
example : bindsToPostfix [.openBrace, .closeBrace, .other] = false := by decide
example : bindsToPostfix [.openBrace, .openBrace, .closeBrace] = false := by decide
example : bindsToPostfix [.other, .closeBrace, .postfixSuffix] = false := by decide

end ParserProofs.LabeledLambdaBinding
