import ParserProofs.Runtime.DuplicateTypeParameterNames

namespace ParserProofs.Tests.DuplicateTypeParameterNames

open ParserProofs.Runtime.DuplicateTypeParameterNames

example : duplicates #[] = #[] := by native_decide
example : duplicates #[1, 2, 3] = #[] := by native_decide
example : duplicates #[1, 2, 2, 1, 2] = #[2, 1] := by native_decide

end ParserProofs.Tests.DuplicateTypeParameterNames
