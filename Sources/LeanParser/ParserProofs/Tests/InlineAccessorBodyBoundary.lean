import ParserProofs.InlineAccessorBodyBoundary

namespace ParserProofs.Tests

open ParserProofs.InlineAccessorBodyBoundary

example : find [1, 5, 0, 6, 8, 0, 9, 2, 5, 0, 6, 7] = 8 := by decide
example : find [1, 5, 6, 21, 0, 22, 5, 7, 6, 23, 7] = 1 := by decide
example : find [1, 5, 6, 21, 0, 22, 5, 7, 6, 23, 8] = 1 := by decide
example : find [1, 5, 6, 21, 0, 22, 5, 7, 6, 23] = 0 := by decide
example : find [0, 24, 1, 5, 6, 8, 0, 9, 2, 5, 0, 6, 7] = 9 := by decide
example : find [0, 24, 2, 5, 0, 6, 8, 0, 9] = 0 := by decide
example : find [0, 5, 1, 5, 6, 8, 0, 9, 6, 2, 5, 0, 6, 7] = 10 := by decide
example : find [2, 5, 0, 5, 0, 6, 6, 7] = 1 := by decide
example : find [2, 5, 0, 5, 0, 6, 7] = 0 := by decide
example : find [1, 5, 6, 0] = 0 := by decide

end ParserProofs.Tests
