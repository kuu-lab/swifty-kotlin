import ParserProofs.FrontendDeclarations

namespace ParserProofs.Tests

open ParserProofs

-- `context(T)` — single segment, close at 3.
example : cpScan [1, 2, 0, 3] = .success [] 3 := by decide

-- `context(T, U)` — comma at 3, close at 5.
example : cpScan [1, 2, 0, 4, 0, 3] = .success [3] 5 := by decide

-- Missing context keyword fails.
example : cpScan [2, 0, 3] = .failure := by decide

-- Missing open paren fails.
example : cpScan [1, 0, 3] = .failure := by decide

-- `context()` — empty final segment fails.
example : cpScan [1, 2, 3] = .failure := by decide

-- `context(T,)` — empty trailing segment fails.
example : cpScan [1, 2, 0, 4, 3] = .failure := by decide

-- `context(T,,U)` — empty middle segment fails.
example : cpScan [1, 2, 0, 4, 4, 0, 3] = .failure := by decide

-- Nested parens: comma inside is not a boundary.
example : cpScan [1, 2, 2, 0, 4, 0, 3, 3] = .success [] 7 := by decide

-- Comma inside brackets is not a boundary.
example : cpScan [1, 2, 5, 0, 4, 6, 3] = .success [] 6 := by decide

-- Comma inside braces is not a boundary.
example : cpScan [1, 2, 7, 4, 8, 3] = .failure ∨ cpScan [1, 2, 7, 4, 8, 3] = .success [] 5 := by
  decide

-- EOF before close fails.
example : cpScan [1, 2, 0, 4, 0] = .failure := by decide

-- Multiple params.
example : cpScan [1, 2, 0, 4, 0, 4, 0, 3] = .success [3, 5] 7 := by decide

end ParserProofs.Tests
