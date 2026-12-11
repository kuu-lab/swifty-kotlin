import ParserProofs.FrontendDeclarations

namespace ParserProofs.Tests

open ParserProofs

-- `context(T)` — single segment, close at 3.
example : cpScan [1, 2, 0, 3] = .success [] 3 := by native_decide

-- `context(T, U)` — comma at 3, close at 5.
example : cpScan [1, 2, 0, 4, 0, 3] = .success [3] 5 := by native_decide

-- Missing context keyword fails.
example : cpScan [2, 0, 3] = .failure := by native_decide

-- Missing open paren fails.
example : cpScan [1, 0, 3] = .failure := by native_decide

-- `context()` — empty final segment fails.
example : cpScan [1, 2, 3] = .failure := by native_decide

-- `context(T,)` — empty trailing segment fails.
example : cpScan [1, 2, 0, 4, 3] = .failure := by native_decide

-- `context(T,,U)` — empty middle segment fails.
example : cpScan [1, 2, 0, 4, 4, 0, 3] = .failure := by native_decide

-- Nested parens: comma inside is not a boundary.
example : cpScan [1, 2, 2, 0, 4, 0, 3, 3] = .success [] 7 := by native_decide

-- Comma inside brackets is not a boundary.
example : cpScan [1, 2, 5, 0, 4, 6, 3] = .success [] 6 := by native_decide

-- Comma inside braces is not a boundary.
example : cpScan [1, 2, 7, 4, 8, 3] = .failure ∨ cpScan [1, 2, 7, 4, 8, 3] = .success [] 5 := by
  native_decide

-- EOF before close fails.
example : cpScan [1, 2, 0, 4, 0] = .failure := by native_decide

-- Multiple params.
example : cpScan [1, 2, 0, 4, 0, 4, 0, 3] = .success [3, 5] 7 := by native_decide

end ParserProofs.Tests
