import ParserProofs.CallableReflectionParameterPlan

set_option warningAsError true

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
