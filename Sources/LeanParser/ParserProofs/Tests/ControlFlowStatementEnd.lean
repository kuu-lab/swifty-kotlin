import ParserProofs.Runtime.FrontendControlFlowRuntime

namespace ParserProofs.Tests

open TypeArguments.FFI
open Runtime.ControlFlowStatementEnd

private def endIndex (tokens : Array Kind) : Nat :=
  scan (fun index => tokens[index]?.getD .other) 0 {} 0 tokens.size

example : endIndex #[] = 0 := by native_decide

example : endIndex #[.elseKeyword, .other] = 0 := by native_decide

example : endIndex #[.other, .openAngle, .elseKeyword] = 2 := by native_decide

example : endIndex #[.ifKeyword, .ifKeyword, .elseKeyword, .elseKeyword, .elseKeyword] = 4 := by
  native_decide

example : endIndex #[.openParen, .elseKeyword, .closeParen, .elseKeyword] = 3 := by
  native_decide

example : endIndex #[.openBracket, .elseKeyword, .closeBracket, .elseKeyword] = 3 := by
  native_decide

example : endIndex #[.openBrace, .ifKeyword, .closeBrace, .elseKeyword] = 3 := by native_decide

example :
    endIndex #[.templateStart, .templateStart, .elseKeyword, .templateEnd,
      .ifKeyword, .templateEnd, .elseKeyword] = 6 := by native_decide

example : endIndex #[.ifKeyword, .templateStart, .elseKeyword, .templateEnd,
    .elseKeyword, .other] = 6 := by native_decide

example : endIndex #[.closeParen, .closeBracket, .closeBrace, .templateEnd, .elseKeyword] = 4 := by
  native_decide

end ParserProofs.Tests
