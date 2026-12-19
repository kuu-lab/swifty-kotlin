import ParserProofs.FoldAccumulator

namespace ParserProofs.Tests.FoldAccumulator

open ParserProofs.FoldAccumulator

example : shouldRetryWithExpected
    #[classKind, classKind, nothingKind, 0, classKind, classKind, 0, 0] 4 false = true := by
  decide +kernel

example : shouldRetryWithExpected #[classKind, nothingKind, classKind, nothingKind] 2 false =
    false := by decide +kernel

example : shouldRetryWithExpected #[classKind, nothingKind, 0] 2 false = false := by decide +kernel

example : shouldRetryWithExpected #[nothingKind, classKind, 0] 1 false = false := by decide +kernel

end ParserProofs.Tests.FoldAccumulator
