import ParserProofs.LocalDestructuring

set_option warningAsError true

namespace ParserProofs.LambdaDestructuringClose

open ParserProofs.LocalDestructuring

/-- Finds the close of a `()` or `[]` lambda destructuring parameter. The scan
    starts after the opening delimiter and reuses the proved outer-close scan:
    nested occurrences of the same delimiter are passed, other delimiters do not
    participate, and exhausting the input without the outer close fails. -/
def closeIndex (input : Input) : Option Nat :=
  if input.count == 0 then
    none
  else
    let opening := input.read 0
    match opening with
    | .openParen => outerClose input.read opening .closeParen 1 0 (input.count - 1)
    | .openBracket => outerClose input.read opening .closeBracket 1 0 (input.count - 1)
    | _ => none

private def inputFromKinds (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index => (kinds[index]?).getD .other⟩

example : closeIndex (inputFromKinds [.openParen, .closeParen]) = some 1 := by decide
example : closeIndex (inputFromKinds [.openParen, .openParen, .closeParen, .closeParen]) = some 3 := by decide
example : closeIndex (inputFromKinds [.openBracket, .openBracket, .closeBracket, .closeBracket]) = some 3 := by decide
example : closeIndex (inputFromKinds [.openParen, .openParen, .closeParen]) = none := by decide
example : closeIndex (inputFromKinds [.openParen, .openBracket, .closeParen]) = some 2 := by decide
example : closeIndex (inputFromKinds [.other, .closeParen]) = none := by decide

end ParserProofs.LambdaDestructuringClose
