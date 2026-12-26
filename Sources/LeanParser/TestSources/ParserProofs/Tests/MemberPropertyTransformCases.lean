import ParserProofs.MemberPropertyToTransform
import ParserProofs.Runtime.MemberPropertyToTransform

section

/-! ## MemberTransformInference -/

namespace ParserProofs.Tests.MemberTransformInference

open ParserProofs.MemberTransformInference

example : encodePlan [.flatMapSequenceNonNull, .flatMapIterableNonNull, .flatMapAny] = 197121 := by rfl
example : encodePlan [.firstNotNullNullableExpected, .firstNotNullFallback] = 1284 := by rfl
example : decide 2 false false false false false true = 1 := by rfl
example : decide 2 false false false false true true = 0 := by rfl
example : decide 0 true true true true false false = 197121 := by rfl

end ParserProofs.Tests.MemberTransformInference

end

section

/-! ## MemberSiteModifiers -/

namespace ParserProofs.Tests.MemberSiteModifiers

open ParserProofs.Runtime.MemberSiteModifiers

private def interfaceModifiers : UInt32 := 0x40012
private def annotationModifiers : UInt32 := 0x400000E

example : (run ⟨1, 1, interfaceModifiers, 0, 0⟩).diagnostics = 0x321 := by decide
example : (run ⟨1, 1, interfaceModifiers, interfaceModifiers, 0⟩).diagnostics = 3 := by decide
example : (run ⟨1, 2, interfaceModifiers, 0, 0⟩).diagnostics = 0x21 := by decide
example : (run ⟨1, 3, interfaceModifiers, 0, 0⟩).diagnostics = 0x21 := by decide
example : (run ⟨2, 1, annotationModifiers, 0, 1⟩).diagnostics = 0x7154 := by decide
example : (run ⟨2, 2, annotationModifiers, 0, 0⟩).diagnostics = 0x6154 := by decide
example : (run ⟨2, 2, annotationModifiers, 0x4000006, 1⟩).diagnostics = 5 := by decide
example : (run ⟨2, 3, annotationModifiers, 0, 1⟩).diagnostics = 0 := by decide
example : (run ⟨0, 1, interfaceModifiers, 0, 0⟩).diagnostics = 0 := by decide

end ParserProofs.Tests.MemberSiteModifiers

end
