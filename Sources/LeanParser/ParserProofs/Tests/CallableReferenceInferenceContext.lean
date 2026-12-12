import ParserProofs.Runtime.CallableReferenceInferenceContext

namespace ParserProofs.Tests.CallableReferenceInferenceContext

open ParserProofs.Runtime.CallableReferenceInferenceContext

example : (run ⟨#[1, 41, 4, 1, 0, 41], 4, 1⟩).postponed = 41 := by native_decide

example :
    let capturedReturn := run ⟨#[2, 41, 4, 2, 0, 0, 41], 4, 2⟩
    capturedReturn.contains = false ∧ capturedReturn.postponed = 41 := by native_decide

example :
    let inputUsesOtherParameter := run ⟨#[1, 41, 1, 42, 3, 1, 4, 3, 1, 2, 0, 41, 42], 8, 3⟩
    inputUsesOtherParameter.contains = true ∧ inputUsesOtherParameter.postponed = (0 : UInt64) - 1 := by
  native_decide

example : (run ⟨#[3, 1, 0], 2, 1⟩).valid = false := by native_decide
example : (run ⟨#[4, 0], 2, 0⟩).valid = false := by native_decide

end ParserProofs.Tests.CallableReferenceInferenceContext
