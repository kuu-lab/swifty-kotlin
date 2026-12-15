import ParserProofs.Runtime.AnnotationDuplicateUses
import ParserProofs.Runtime.AnnotationRepeatability

namespace ParserProofs.Tests.AnnotationRepeatability

open ParserProofs.Runtime

example : (AnnotationDuplicateUses.run ⟨#[]⟩).duplicates = #[] := by decide +kernel

example :
    (AnnotationDuplicateUses.run ⟨#[10, 1, 20, 1, 10, 2, 20, 1, 10, 1, 10, 1, 10, 2]⟩).duplicates
      = #[0, 0, 0, 1, 1, 1, 1] := by native_decide

example : (AnnotationRepeatability.run ⟨false, false⟩).reject = true := by decide
example : (AnnotationRepeatability.run ⟨true, false⟩).reject = false := by decide
example : (AnnotationRepeatability.run ⟨false, true⟩).reject = false := by decide
example : (AnnotationRepeatability.run ⟨true, true⟩).reject = false := by decide

end ParserProofs.Tests.AnnotationRepeatability
