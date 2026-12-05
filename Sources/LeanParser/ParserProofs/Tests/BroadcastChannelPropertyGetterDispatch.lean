import ParserProofs.BroadcastChannelPropertyGetterDispatch

namespace ParserProofs.Tests.BroadcastChannelPropertyGetterDispatch

open ParserProofs.BroadcastChannelPropertyGetterDispatch

def validInput : Input := {
  receiverSymbol := some 10
  broadcastChannelSymbol := some 10
  ownerKind := .interface
  propertyKind := .property
  calleeKind := .property
  propertyRuntimeBridge := true
  accessorRuntimeBridge := false
  getterSlot := some 4
  extensionGetterSymbol := some 20
  syntheticGetterSymbol := 30
  interfaceTypeID := 40
}

example : plan validInput = some {
    getterSymbol := 20
    interfaceTypeID := 40
    methodSlot := 4
    usesExtensionGetter := true
  } := by rfl

example : (plan { validInput with extensionGetterSymbol := none }) = some {
    getterSymbol := 30
    interfaceTypeID := 40
    methodSlot := 4
    usesExtensionGetter := false
  } := by rfl

example : plan { validInput with receiverSymbol := some 11 } = none := by rfl
example : plan { validInput with ownerKind := .other } = none := by rfl
example : plan { validInput with propertyKind := .other } = none := by rfl
example : plan { validInput with calleeKind := .setterAccessor } = none := by rfl
example : plan { validInput with propertyRuntimeBridge := false, accessorRuntimeBridge := false } = none := by rfl
example : plan { validInput with getterSlot := none } = none := by rfl

end ParserProofs.Tests.BroadcastChannelPropertyGetterDispatch
