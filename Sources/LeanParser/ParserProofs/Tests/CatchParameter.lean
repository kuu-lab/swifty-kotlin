import ParserProofs.FrontendControlFlow

namespace ParserProofs.Tests.CatchParameter

open ParserProofs

-- `(x: E)` — name, colon, type of width 1, close consumed by the skip.
example : catchParamScan { tokens := [1, 5, 4, 0, 2], annotationWidth := 0, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 5 } := by native_decide

-- Missing open paren: only the declaration diagnostic, nothing consumed.
example : catchParamScan { tokens := [5], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := false, namePresent := false, colonPresent := false,
      diagDeclare := true, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 0 } := by native_decide

-- Missing name: declaration diagnostic fires, skip still consumes to close.
example : catchParamScan { tokens := [1, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := false, colonPresent := false,
      diagDeclare := true, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 2 } := by native_decide

-- Missing colon after the name.
example : catchParamScan { tokens := [1, 5, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := true, colonPresent := false,
      diagDeclare := false, diagExpectColon := true, diagExpectType := false,
      diagExpectClose := false, consumed := 3 } := by native_decide

-- Failed type parse: type diagnostic fires, close check happens after the colon.
example : catchParamScan { tokens := [1, 5, 4, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := true,
      diagExpectClose := false, consumed := 4 } := by native_decide

-- Missing close paren: close diagnostic fires and the skip consumes nested input.
example : catchParamScan { tokens := [1, 5, 4, 0, 1, 2, 2], annotationWidth := 0, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := true, consumed := 7 } := by native_decide

-- Annotations consume their oracle width before the name.
example : catchParamScan { tokens := [1, 3, 0, 5, 4, 0, 2], annotationWidth := 2, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 7 } := by native_decide

-- The skip consumes nested parens uniformly.
example : cpSkipParens 1 [1, 1, 2, 2, 2] 0 = 5 := by native_decide

-- EOF inside the skip consumes everything.
example : cpSkipParens 1 [0, 0] 0 = 2 := by native_decide

end ParserProofs.Tests.CatchParameter
