import ParserProofs.Runtime.EnumEntryFallback

namespace ParserProofs.Tests.EnumEntryFallback

open ParserProofs.Runtime.EnumEntryFallback
open TypeArguments.FFI

private def rangesFromKinds (tokens : Array Kind) : List (Nat × Nat) :=
  (segmentRanges (fun index => tokens[index]?.getD .other) tokens.size).toList

example : rangesFromKinds #[.identifier, .openBrace, .comma, .enumKeyword, .comma, .comma,
    .companionKeyword, .semicolon, .identifier, .closeBrace] = [(3, 4), (6, 7)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openParen, .identifier, .comma, .identifier,
    .closeParen, .comma, .companionKeyword, .closeBrace, .identifier] = [(1, 7), (8, 9)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openBrace, .identifier, .semicolon, .identifier,
    .closeBrace, .comma, .companionKeyword, .closeBrace] = [(1, 7), (8, 9)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openBracket, .identifier, .comma, .identifier,
    .closeBracket, .openAngle, .identifier, .comma, .identifier, .closeAngle, .comma,
    .companionKeyword] = [(1, 12), (13, 14)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openBrace, .funKeyword, .identifier,
    .closeBrace, .comma, .constructorKeyword, .comma, .companionKeyword, .semicolon] =
    [(9, 10)] := by
  decide

example : rangesFromKinds #[.identifier, .comma, .identifier, .semicolon, .closeBrace] = [] := by
  decide

end ParserProofs.Tests.EnumEntryFallback
