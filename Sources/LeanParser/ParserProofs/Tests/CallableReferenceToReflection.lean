import ParserProofs.CallableReferenceToReflection

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
open ParserProofs.CallableReferenceBranchAdaptation

example : plans true 1 1 [⟨false, true, true, [.block 11, .block 12, .functionReference 13]⟩] =
    [⟨0, 13, [12, 11]⟩] := by
  native_decide

example : plans true 2 2 [
    ⟨false, true, true, [.functionReference 21]⟩,
    ⟨false, true, true, [.block 30, .functionReference 31]⟩
  ] = [⟨0, 21, []⟩, ⟨1, 31, [30]⟩] := by
  native_decide
end

section
namespace ParserProofs.Tests.CallableReflectionParameterPlan

open ParserProofs.CallableReflectionParameterPlan

def memberContextInput : Input := {
  parameterCount := 4,
  receiverCount := 1,
  contextParameterCount := 1,
  contextParameterSymbolCount := 2,
  valueParameterSymbolCount := 2,
  optionalFlags := #[true, false],
  varargFlags := #[false, true],
  isSetter := false,
  hasReceiverTargetInfo := true,
  receiverMatchesContext := false,
  isExtensionPropertyReceiver := false,
  receiverOwnerIsClassLike := true
}

example : (parameterPlan memberContextInput 0).kind = 0 := by decide
example : (parameterPlan memberContextInput 1).nameSource = NameSource.context := by decide
example : (parameterPlan memberContextInput 1).nameIndex = 1 := by decide
example : (parameterPlan memberContextInput 1).kind = 3 := by decide
example : (parameterPlan memberContextInput 2).nameIndex = 0 := by decide
example : (parameterPlan memberContextInput 2).valueParameterIndex = some 0 := by decide
example : (parameterPlan memberContextInput 2).isOptional = true := by decide
example : (parameterPlan memberContextInput 3).nameIndex = 1 := by decide
example : (parameterPlan memberContextInput 3).isVararg = true := by decide

def setterInput : Input := {
  parameterCount := 2,
  receiverCount := 1,
  contextParameterCount := 0,
  contextParameterSymbolCount := 0,
  valueParameterSymbolCount := 1,
  optionalFlags := #[false],
  varargFlags := #[false],
  isSetter := true,
  hasReceiverTargetInfo := true,
  receiverMatchesContext := false,
  isExtensionPropertyReceiver := true,
  receiverOwnerIsClassLike := true
}

example : (parameterPlan setterInput 1).nameSource = NameSource.setter := by decide
example : (parameterPlan setterInput 0).kind = 1 := by decide
example : (parameterPlan setterInput 1).kind = 2 := by decide

end ParserProofs.Tests.CallableReflectionParameterPlan
end
