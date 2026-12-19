import ParserProofs.FrontendLiterals

namespace ParserProofs.Tests.TemplateScan

open ParserProofs

private def bytes (s : String) : List UInt8 := s.toUTF8.toList

-- A lone `}` at depth 1 closes the template body at its exact position.
example : tsScanBody (bytes "}") 0 1 = .terminal [(3, 0, 1)] := by decide +kernel

-- Nested braces produce open/mid-close/final-close in order with exact ranges.
example : tsScanBody (bytes "{}}") 0 1 =
    .terminal [(1, 0, 1), (2, 1, 2), (3, 2, 3)] := by decide +kernel

-- A `}` inside a line comment never closes the template; scanning stops at the
-- real closing brace after the newline.
example : tsScanBody (bytes "// }\n}") 0 1 = .terminal [(3, 5, 6)] := by decide +kernel

-- A `}` inside a block comment never closes the template.
example : tsScanBody (bytes "/* } */ }") 0 1 = .terminal [(3, 8, 9)] := by decide +kernel

-- Nested block comments: the close inside the inner comment is inert and the
-- outer comment must close before scanning resumes.
example : tsScanBody (bytes "/* /* } */ } */ }") 0 1 = .terminal [(3, 16, 17)] := by decide +kernel

-- An unterminated block comment consumes to EOF; the template is unterminated
-- and stops exactly at the end of input.
example : tsScanBody (bytes "/* }") 0 1 = .terminal [(4, 4, 4)] := by decide +kernel

-- A `}` inside a backticked identifier never closes the template.
example : tsScanBody (bytes "`}` }") 0 1 = .terminal [(3, 4, 5)] := by decide +kernel

-- Quotes pause the scan *before* any byte inside the string is examined, so a
-- `}` inside a string can never be observed as a closing brace.
example : tsScanBody (bytes "\"}") 0 1 = .pause 1 [(5, 0, 1)] := by decide +kernel

-- Three quotes open a raw string pause of width 3.
example : tsScanBody (bytes "\"\"\"x") 0 1 = .pause 1 [(6, 0, 3)] := by decide +kernel

-- Exactly two quotes are still a normal string pause of width 1.
example : tsScanBody (bytes "\"\"x") 0 1 = .pause 1 [(5, 0, 1)] := by decide +kernel

-- A char literal quote pauses with width 1.
example : tsScanBody (bytes "'") 0 1 = .pause 1 [(7, 0, 1)] := by decide +kernel

-- `${` pauses for the nested template recursion.
example : tsScanBody (bytes "${") 0 1 = .pause 1 [(8, 0, 2)] := by decide +kernel

-- `$` not followed by `{` is plain content; scanning continues past it.
example : tsScanBody (bytes "$x}") 0 1 = .terminal [(3, 2, 3)] := by decide +kernel

-- EOF in normal mode is an unterminated stop exactly at the end of input.
example : tsScanBody (bytes "abc") 0 1 = .terminal [(4, 3, 3)] := by decide +kernel

-- Braces opened before a pause are reported in the paused depth so the host
-- can resume the scan with the correct depth.
example : tsScanBody (bytes "{ \"") 0 1 = .pause 2 [(1, 0, 1), (5, 2, 3)] := by decide +kernel

-- Resuming at depth 2: the first `}` is a mid-close, the second the final close.
example : tsScanBody (bytes "}}") 0 2 = .terminal [(2, 0, 1), (3, 1, 2)] := by decide +kernel

-- Content bytes including operator characters never close.
example : tsScanBody (bytes "a + b}") 0 1 = .terminal [(3, 5, 6)] := by decide +kernel

end ParserProofs.Tests.TemplateScan
