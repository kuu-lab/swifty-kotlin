import ParserProofs.SemaObjectsVisibility

namespace ParserProofs.Tests.EntryPointSelection

open ParserProofs.EntryPointSelection

example : choose [
    ⟨false, true, true, asciiBytes "main", asciiBytes "pkg.main"⟩,
    ⟨true, true, true, asciiBytes "script", asciiBytes "pkg.Script"⟩
  ] none = some 1 := by native_decide
example : choose [
    ⟨false, true, true, asciiBytes "main", asciiBytes "pkg.first"⟩,
    ⟨false, true, true, asciiBytes "main", asciiBytes "pkg.second"⟩
  ] none = some 0 := by native_decide
example : choose [⟨false, true, true, asciiBytes "main", asciiBytes "pkg.main"⟩]
    (some (asciiBytes "pkg.missing")) = none := by native_decide
example : choose [
    ⟨false, true, false, asciiBytes "main", asciiBytes "pkg.main"⟩,
    ⟨false, true, true, asciiBytes "main", asciiBytes "pkg.second"⟩
  ] none = some 1 := by native_decide

end ParserProofs.Tests.EntryPointSelection
