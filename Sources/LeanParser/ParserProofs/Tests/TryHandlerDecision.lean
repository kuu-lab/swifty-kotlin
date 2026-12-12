import ParserProofs.FrontendControlFlow

namespace ParserProofs.Tests

open ParserProofs

example : thDecide 1 0 = { isHandlerKeyword := true, accepts := true } := by native_decide

example : thDecide 2 0 = { isHandlerKeyword := true, accepts := true } := by native_decide

-- catch/finally followed by `@` is rejected — the annotated or labeled use is
-- left for the following declaration.
example : thDecide 1 3 = { isHandlerKeyword := true, accepts := false } := by native_decide
example : thDecide 2 3 = { isHandlerKeyword := true, accepts := false } := by native_decide

example : thDecide 0 0 = { isHandlerKeyword := false, accepts := false } := by native_decide
example : thDecide 3 0 = { isHandlerKeyword := false, accepts := false } := by native_decide

-- Exhaustive acceptance grid over the relevant token classes.
example : thDecide 0 0 = { isHandlerKeyword := false, accepts := false } := by native_decide
example : thDecide 0 1 = { isHandlerKeyword := false, accepts := false } := by native_decide
example : thDecide 0 2 = { isHandlerKeyword := false, accepts := false } := by native_decide
example : thDecide 0 3 = { isHandlerKeyword := false, accepts := false } := by native_decide
example : thDecide 1 0 = { isHandlerKeyword := true, accepts := true } := by native_decide
example : thDecide 1 1 = { isHandlerKeyword := true, accepts := true } := by native_decide
example : thDecide 1 2 = { isHandlerKeyword := true, accepts := true } := by native_decide
example : thDecide 1 3 = { isHandlerKeyword := true, accepts := false } := by native_decide
example : thDecide 2 0 = { isHandlerKeyword := true, accepts := true } := by native_decide
example : thDecide 2 1 = { isHandlerKeyword := true, accepts := true } := by native_decide
example : thDecide 2 2 = { isHandlerKeyword := true, accepts := true } := by native_decide
example : thDecide 2 3 = { isHandlerKeyword := true, accepts := false } := by native_decide
example : thDecide 3 0 = { isHandlerKeyword := false, accepts := false } := by native_decide
example : thDecide 3 1 = { isHandlerKeyword := false, accepts := false } := by native_decide
example : thDecide 3 2 = { isHandlerKeyword := false, accepts := false } := by native_decide
example : thDecide 3 3 = { isHandlerKeyword := false, accepts := false } := by native_decide

end ParserProofs.Tests
