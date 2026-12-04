import ParserProofs.LombokPropertySelection

namespace ParserProofs.Tests.LombokPropertySelection

open ParserProofs.LombokPropertySelection

example : selectIndexes fixture = [1, 2] := by native_decide
example : selectIndexes { fixture with
    ofNames := [asciiBytes "first", asciiBytes "second"]
    excludedNames := [asciiBytes "first", asciiBytes "second"]
    onlyExplicitlyIncluded := true
  } = [0, 1] := by native_decide
example : selectIndexes { fixture with onlyExplicitlyIncluded := true } = [2] := by native_decide

end ParserProofs.Tests.LombokPropertySelection
