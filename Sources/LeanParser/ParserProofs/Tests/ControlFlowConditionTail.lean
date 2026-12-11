import ParserProofs.Runtime.FrontendExpressionsClosuresRuntime

namespace TypeArguments.FFI

private def tailInput (tokens : List Kind) : Input :=
  ⟨tokens.length, fun index => { kind := (tokens.reverse[index]?).getD .eof }⟩

example : endsWithControlFlowCondition
    (tailInput [.whileKeyword, .openParen, .identifier, .closeParen]) false = true := rfl

example : endsWithControlFlowCondition
    (tailInput [.doKeyword, .openBrace, .closeBrace, .whileKeyword, .openParen, .identifier, .closeParen])
    false = false := rfl

example : endsWithControlFlowCondition
    (tailInput [.identifier, .at, .doKeyword, .nonToken, .whileKeyword, .openParen, .identifier, .closeParen])
    true = false := rfl

end TypeArguments.FFI
