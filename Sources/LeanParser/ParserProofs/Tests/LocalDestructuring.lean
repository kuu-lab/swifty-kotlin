import ParserProofs.LocalDestructuring

namespace ParserProofs.LocalDestructuring.Tests

private def input (tokens : List Kind) : Input := ⟨tokens.length, fun index => tokens[index]?.getD .other⟩

-- Local and lambda patterns both match their own delimiter kind. Local recovery
-- skips empty or invalid entries and accepts aliases without `val` or `var`.
example : scan (input [.valKeyword, .missing, .openParen, .comma, .discard, .comma, .comma,
    .name, .openAngle, .name, .comma, .name, .closeAngle, .assign, .name, .comma,
    .closeParen, .assign, .name]) 1 false =
    some ⟨2, 16, 18, [⟨none, none, .existing⟩, ⟨some 7, some 14, .existing⟩]⟩ := by decide

example : scan (input [.openBracket, .valKeyword, .name, .assign, .name, .comma,
    .varKeyword, .name, .assign, .discard, .comma, .closeBracket, .assign, .name]) 0 true =
    some ⟨0, 11, 13, [⟨some 2, some 4, .immutable⟩, ⟨some 7, none, .mutable⟩]⟩ := by decide

example : scan (input [.openParen, .valKeyword, .name, .comma, .varKeyword, .name,
    .closeParen, .assign, .name]) 0 true =
    some ⟨0, 6, 8, [⟨some 2, none, .immutable⟩, ⟨some 5, none, .mutable⟩]⟩ := by decide

example : scan (input [.valKeyword, .openParen, .valKeyword, .name, .closeParen, .assign, .name]) 1 false =
    some ⟨1, 4, 6, [⟨some 2, none, .existing⟩]⟩ := by decide

example : scan (input [.valKeyword, .openBracket, .valKeyword, .closeBracket, .assign, .name]) 1 false =
    some ⟨1, 3, 5, [⟨some 2, none, .existing⟩]⟩ := by decide

example : scan (input [.openBracket, .valKeyword, .other, .comma, .name, .assign,
    .comma, .name, .closeBracket, .assign]) 0 true =
    some ⟨0, 8, 10, [⟨some 4, none, .existing⟩, ⟨some 7, none, .existing⟩]⟩ := by decide

example : scan (input [.openBracket, .valKeyword, .name, .comma, .name,
    .closeBracket, .assign, .name]) 0 true = none := by decide

example : scan (input [.openParen, .name, .openBracket, .closeParen, .assign, .name]) 0 true =
    some ⟨0, 3, 5, [⟨some 1, none, .existing⟩]⟩ := by decide

example : scan (input [.openParen, .name, .openParen, .closeParen, .closeBracket,
    .assign, .name]) 0 true = none := by decide

example : scan (input [.openParen, .name, .closeParen, .name]) 0 true = none := by decide

example : scan (input [.openParen, .comma, .other, .comma, .closeParen, .assign, .name]) 0 true = none := by decide

end ParserProofs.LocalDestructuring.Tests
