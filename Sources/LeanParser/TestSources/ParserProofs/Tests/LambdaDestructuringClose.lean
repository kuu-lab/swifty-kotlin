import ParserProofs.Lambda

namespace ParserProofs.Tests.LambdaDestructuringClose

open ParserProofs.LambdaDestructuringClose
open ParserProofs.LocalDestructuring

private def inputFromKinds (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index => (kinds[index]?).getD .other⟩

example : closeIndex (inputFromKinds [.openParen, .closeParen]) = some 1 := by decide
example : closeIndex (inputFromKinds [.openParen, .openParen, .closeParen, .closeParen]) = some 3 := by decide
example : closeIndex (inputFromKinds [.openBracket, .openBracket, .closeBracket, .closeBracket]) = some 3 := by decide
example : closeIndex (inputFromKinds [.openParen, .openParen, .closeParen]) = none := by decide
example : closeIndex (inputFromKinds [.openParen, .openBracket, .closeParen]) = some 2 := by decide
example : closeIndex (inputFromKinds [.other, .closeParen]) = none := by decide

end ParserProofs.Tests.LambdaDestructuringClose
