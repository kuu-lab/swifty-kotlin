import ParserProofs.JVMTypeCheckSelectionAndValidation

namespace ParserProofs.Tests.JVMTypeCheckSelection

open ParserProofs.JVMTypeCheckSelection

example : decideCast ⟨true, true, true, true, some .mutableList, true, true, false⟩ = .runtimeToken := by native_decide
example : decideCast ⟨true, true, false, true, some .mutableList, true, true, false⟩ = .inlineReified := by native_decide
example : decideCast ⟨true, true, false, false, some .mutableList, true, true, false⟩ = .mutableSafe := by native_decide
example : decideCast ⟨false, true, false, false, some .mutableList, true, true, false⟩ = .mutableUnsafeNullable := by native_decide
example : decideCast ⟨false, true, false, false, some .mutableList, false, true, false⟩ = .mutableUnsafeNonNull := by native_decide
example : decideCast ⟨false, true, false, false, none, false, true, true⟩ = .referenceUnsafeNullError := by native_decide
example : decideCast ⟨false, true, false, false, none, true, true, true⟩ = .referenceUnsafeConvert := by native_decide
example : decideCast ⟨true, false, false, false, none, true, true, true⟩ = .referenceSafeInstanceOf := by native_decide
example : decideCast ⟨true, false, false, false, none, true, true, false⟩ = .unsupportedSafeCast := by native_decide
example : castInlineOperation ⟨false, true, false, true, none, false, false, true⟩ = 1 := by native_decide
example : castInlineOperation ⟨true, true, false, true, none, false, false, true⟩ = 2 := by native_decide
example : castInlineOperation ⟨true, true, true, true, none, false, false, true⟩ = 0 := by native_decide

example : decideInstanceCheck ⟨true, true, some .mutableList, false, false, true⟩ = .runtimeToken := by native_decide
example : decideInstanceCheck ⟨false, true, some .mutableList, false, false, true⟩ = .inlineReified := by native_decide
example : decideInstanceCheck ⟨false, false, some .mutableList, false, false, true⟩ = .needReferenceFacts := by native_decide
example : decideInstanceCheck ⟨false, false, some .mutableList, true, false, true⟩ = .unsupported := by native_decide
example : decideInstanceCheck ⟨false, false, some .mutableList, true, true, true⟩ = .mutableCollectionCheck := by native_decide
example : decideInstanceCheck ⟨false, false, none, true, true, true⟩ = .referenceInstanceOf := by native_decide
example : instanceNullIsInstance ⟨false, false, some .mutableList, true, true, true⟩ = true := by native_decide
example : instanceNullIsInstance ⟨false, false, none, true, true, false⟩ = false := by native_decide
example : instanceNullIsInstance ⟨true, false, some .mutableList, false, false, true⟩ = false := by native_decide

end ParserProofs.Tests.JVMTypeCheckSelection
