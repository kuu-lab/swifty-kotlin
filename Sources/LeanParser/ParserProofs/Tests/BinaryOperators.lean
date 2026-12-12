import ParserProofs.FrontendOperators

namespace ParserProofs.Tests.BinaryOperators

open ParserProofs.BinaryOperators

example : binaryOperator .plus .none = some .add := by decide
example : binaryOperator .questionColon .none = some .elvis := by decide
example : binaryOperator .dotDotLt .none = some .rangeUntil := by decide
example : binaryOperator .identifier .downTo = some .downTo := by decide
example : binaryOperator .identifier .step = some .step := by decide
example : binaryOperator .identifier .other = none := by decide
example : precedence .multiply = 120 := by decide
example : precedence .downTo = 95 := by decide
example : precedence .elvis = 90 := by decide
example : precedence .logicalOr = 50 := by decide
example : isRightAssociative .elvis = true := by decide
example : isRightAssociative .add = false := by decide

end ParserProofs.Tests.BinaryOperators
