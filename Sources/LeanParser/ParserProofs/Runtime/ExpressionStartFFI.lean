import ParserProofs.ExpressionStart

set_option warningAsError true

namespace ParserProofs.Runtime.ExpressionStartFFI

open ParserProofs.ExpressionStart

@[export kswiftk_lean_can_start_expression]
def canStartExpressionFFI (token : UInt8) : UInt8 :=
  if canStartExpression (inputFromCode token.toNat) then 1 else 0

end ParserProofs.Runtime.ExpressionStartFFI
