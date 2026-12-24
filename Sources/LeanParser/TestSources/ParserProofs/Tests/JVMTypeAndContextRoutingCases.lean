import ParserProofs.Runtime.JVMCallsContextRuntime
import ParserProofs.JVMTypeCheckSelectionAndValidation

namespace ParserProofs.Tests.JVMContextScalarRouting

open ParserProofs.Runtime

example (memberExtension : Bool) :
    (JVMImplicitReceiverPlan.run ⟨memberExtension⟩).candidates =
      JVMImplicitReceiverFFI.compute memberExtension := rfl

example (input : JVMImportedContextArgumentMode.Input) :
    (JVMImportedContextArgumentMode.run input).mode =
      JVMImportedContextArgumentsFFI.compute input.contextCount input.sourceCount
        input.signatureContextCount input.signatureParameterCount input.hasReceiver
        input.hasContextMapping := rfl

#guard (JVMImplicitReceiverPlan.run ⟨false⟩).candidates == 0x04030201
#guard (JVMImplicitReceiverPlan.run ⟨true⟩).candidates == 0x040301
#guard (JVMImportedContextArgumentMode.run ⟨1, 1, 0, 2, false, false⟩).mode == 1
#guard (JVMImportedContextArgumentMode.run ⟨1, 0, 1, 1, false, false⟩).mode == 2
#guard (JVMImportedContextArgumentMode.run ⟨1, 0, 0, 0, false, false⟩).mode == 0

end ParserProofs.Tests.JVMContextScalarRouting

section

/- Original module: JVMTypeCheckSelection. -/

namespace ParserProofs.Tests.JVMTypeCheckSelection

open ParserProofs.JVMTypeCheckSelection

example : decideCast ⟨true, true, true, true, some .mutableList, true, true, false⟩ = .runtimeToken := by decide
example : decideCast ⟨true, true, false, true, some .mutableList, true, true, false⟩ = .inlineReified := by decide
example : decideCast ⟨true, true, false, false, some .mutableList, true, true, false⟩ = .mutableSafe := by decide
example : decideCast ⟨false, true, false, false, some .mutableList, true, true, false⟩ = .mutableUnsafeNullable := by decide
example : decideCast ⟨false, true, false, false, some .mutableList, false, true, false⟩ = .mutableUnsafeNonNull := by decide
example : decideCast ⟨false, true, false, false, none, false, true, true⟩ = .referenceUnsafeNullError := by decide
example : decideCast ⟨false, true, false, false, none, true, true, true⟩ = .referenceUnsafeConvert := by decide
example : decideCast ⟨true, false, false, false, none, true, true, true⟩ = .referenceSafeInstanceOf := by decide
example : decideCast ⟨true, false, false, false, none, true, true, false⟩ = .unsupportedSafeCast := by decide
example : castInlineOperation ⟨false, true, false, true, none, false, false, true⟩ = 1 := by decide
example : castInlineOperation ⟨true, true, false, true, none, false, false, true⟩ = 2 := by decide
example : castInlineOperation ⟨true, true, true, true, none, false, false, true⟩ = 0 := by decide

example : decideInstanceCheck ⟨true, true, some .mutableList, false, false, true⟩ = .runtimeToken := by decide
example : decideInstanceCheck ⟨false, true, some .mutableList, false, false, true⟩ = .inlineReified := by decide
example : decideInstanceCheck ⟨false, false, some .mutableList, false, false, true⟩ = .needReferenceFacts := by decide
example : decideInstanceCheck ⟨false, false, some .mutableList, true, false, true⟩ = .unsupported := by decide
example : decideInstanceCheck ⟨false, false, some .mutableList, true, true, true⟩ = .mutableCollectionCheck := by decide
example : decideInstanceCheck ⟨false, false, none, true, true, true⟩ = .referenceInstanceOf := by decide
example : instanceNullIsInstance ⟨false, false, some .mutableList, true, true, true⟩ = true := by decide
example : instanceNullIsInstance ⟨false, false, none, true, true, false⟩ = false := by decide
example : instanceNullIsInstance ⟨true, false, some .mutableList, false, false, true⟩ = false := by decide

end ParserProofs.Tests.JVMTypeCheckSelection

end
