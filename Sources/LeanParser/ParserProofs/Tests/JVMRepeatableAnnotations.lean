import ParserProofs.Runtime.JVMRepeatableAnnotationGroups

namespace ParserProofs.Tests.JVMRepeatableAnnotations

open ParserProofs.JVMRepeatableAnnotations

example : groupIndices #[] = #[] := by native_decide

example : groupIndices #[4, 2, 4, 7, 2, 4, 9] = #[[0, 2, 5], [1, 4], [3], [6]] := by
  native_decide

example : groupIndices #[256, 0xffffffffffffffff, 0, 256, 0xffffffffffffffff] = #[[0, 3], [1, 4], [2]] := by
  native_decide

example : (Runtime.JVMRepeatableAnnotationGroups.run ⟨#[4, 2, 4, 7, 2]⟩).words =
    #[2, 0, 2, 2, 1, 4, 1, 3] := by
  native_decide

end ParserProofs.Tests.JVMRepeatableAnnotations
