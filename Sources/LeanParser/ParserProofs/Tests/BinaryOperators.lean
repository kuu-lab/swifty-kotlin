import ParserProofs.FrontendOperators

namespace ParserProofs.Tests.BinaryOperators

open ParserProofs.BinaryOperators

example : binaryOperator .plus .none = some .add := by native_decide
example : binaryOperator .questionColon .none = some .elvis := by native_decide
example : binaryOperator .dotDotLt .none = some .rangeUntil := by native_decide
example : binaryOperator .identifier .downTo = some .downTo := by native_decide
example : binaryOperator .identifier .step = some .step := by native_decide
example : binaryOperator .identifier .other = none := by native_decide
example : precedence .multiply = 120 := by native_decide
example : precedence .downTo = 95 := by native_decide
example : precedence .elvis = 90 := by native_decide
example : precedence .logicalOr = 50 := by native_decide
example : isRightAssociative .elvis = true := by native_decide
example : isRightAssociative .add = false := by native_decide

end ParserProofs.Tests.BinaryOperators
