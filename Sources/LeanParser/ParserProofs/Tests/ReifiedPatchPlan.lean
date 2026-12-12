import ParserProofs.TypeAliasNullReified

namespace ParserProofs.Tests.ReifiedPatchPlan

open ParserProofs.ReifiedPatchPlan

example : decide ⟨0, 0xBD, 0, true, false, false, true, false⟩ = .anewarray := by native_decide
example : decide ⟨1, 0xC0, 0, true, false, false, true, false⟩ = .checkcastNotNull := by native_decide
example : decide ⟨1, 0xC0, 0, true, true, false, true, false⟩ = .checkcast := by native_decide
example : decide ⟨2, 0xC0, 0, true, false, false, true, false⟩ = .safeCastHelper := by native_decide
example : decide ⟨3, 0xC1, 0, true, false, false, true, false⟩ = .instanceOf := by native_decide
example : decide ⟨3, 0xC1, 0, true, false, true, true, false⟩ = .isOrNullHelper := by native_decide
example : decide ⟨4, 0x12, 0, true, false, false, true, false⟩ = .ldcClass := by native_decide
example : decide ⟨4, 0x13, 0, true, false, false, true, false⟩ = .ldcClass := by native_decide
example : decide ⟨6, 0x01, 0, true, false, false, false, false⟩ = .typeOfHelper := by native_decide
example : decide ⟨6, 0x01, 0, false, false, false, true, false⟩ = .rejectMissingTypeArgument := by native_decide
example : decide ⟨0, 0xBD, 0, true, false, false, false, false⟩ = .rejectUnsupportedClassType := by native_decide
example : decide ⟨1, 0xBD, 0, true, false, false, true, false⟩ = .rejectUnsupportedForm := by native_decide

end ParserProofs.Tests.ReifiedPatchPlan
