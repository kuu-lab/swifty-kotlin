import ParserProofs.PostfixDispatch

namespace ParserProofs.Tests.PostfixDispatch

open ParserProofs.PostfixDispatch

example : postfixDispatch .lParen .eof .eof = .call := by native_decide
example : postfixDispatch .lBrace .eof .eof = .trailingLambda := by native_decide
example : postfixDispatch .lBracket .eof .eof = .indexedAccess := by native_decide
example : postfixDispatch .plusPlus .eof .eof = .increment := by native_decide
example : postfixDispatch .minusMinus .eof .eof = .decrement := by native_decide
example : postfixDispatch .bangBang .eof .eof = .nullAssert := by native_decide
example : postfixDispatch .doubleColon .eof .eof = .callableReference := by native_decide
example : postfixDispatch .dot .eof .eof = .memberAccess := by native_decide
example : postfixDispatch .questionDot .eof .eof = .safeMemberAccess := by native_decide
example : postfixDispatch .lessThan .eof .eof = .typeArguments := by native_decide
example : postfixDispatch .question .eof .eof = .questionCallableReference := by native_decide
example : postfixDispatch .labelName .at .lBrace = .labeledTrailingLambda := by native_decide
example : postfixDispatch .labelName .at .eof = .stop := by native_decide
example : postfixDispatch .labelName .eof .lBrace = .stop := by native_decide
example : postfixDispatch .other .at .lBrace = .stop := by native_decide
example : isPostfixSuffixStart .question = false := by native_decide
example : isPostfixSuffixStart .dot = true := by native_decide

end ParserProofs.Tests.PostfixDispatch
