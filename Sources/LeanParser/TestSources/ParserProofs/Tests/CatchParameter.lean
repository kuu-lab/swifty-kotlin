import ParserProofs.FrontendControlFlow

namespace ParserProofs.Tests.CatchParameter

open ParserProofs

-- `(x: E)` — name, colon, type of width 1, close consumed by the skip.
example : catchParamScan { tokens := [1, 5, 4, 0, 2], annotationWidth := 0, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 5 } := by decide

-- Missing open paren: only the declaration diagnostic, nothing consumed.
example : catchParamScan { tokens := [5], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := false, namePresent := false, colonPresent := false,
      diagDeclare := true, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 0 } := by decide

-- Missing name: declaration diagnostic fires, skip still consumes to close.
example : catchParamScan { tokens := [1, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := false, colonPresent := false,
      diagDeclare := true, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 2 } := by decide

-- Missing colon after the name.
example : catchParamScan { tokens := [1, 5, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := true, colonPresent := false,
      diagDeclare := false, diagExpectColon := true, diagExpectType := false,
      diagExpectClose := false, consumed := 3 } := by decide

-- Failed type parse: type diagnostic fires, close check happens after the colon.
example : catchParamScan { tokens := [1, 5, 4, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := true,
      diagExpectClose := false, consumed := 4 } := by decide

-- Missing close paren: close diagnostic fires and the skip consumes nested input.
example : catchParamScan { tokens := [1, 5, 4, 0, 1, 2, 2], annotationWidth := 0, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := true, consumed := 7 } := by decide

-- Annotations consume their oracle width before the name.
example : catchParamScan { tokens := [1, 3, 0, 5, 4, 0, 2], annotationWidth := 2, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 7 } := by decide

-- The skip consumes nested parens uniformly.
example : cpSkipParens 1 [1, 1, 2, 2, 2] 0 = 5 := by decide

-- EOF inside the skip consumes everything.
example : cpSkipParens 1 [0, 0] 0 = 2 := by decide

end ParserProofs.Tests.CatchParameter
