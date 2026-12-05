set_option warningAsError true

namespace ParserProofs.PropertyReferenceInterfaceRegistration

structure Input where
  methodKind : UInt8
  setterAvailable : UInt8
  implementationReturnsString : UInt8
  interfaceSignatureAvailable : UInt8
  deriving BEq, DecidableEq, Repr

inductive Route where
  | omitted
  | getterItableBridge
  | getterErasedStringBridge
  | setterItableBridge
  | getDelegateItableBridge
  deriving BEq, DecidableEq, Repr

def select (input : Input) : Route :=
  if input.methodKind == 1 || input.methodKind == 2 then
    if input.implementationReturnsString != 0 && input.interfaceSignatureAvailable != 0 then
      .getterErasedStringBridge
    else
      .getterItableBridge
  else if input.methodKind == 3 && input.setterAvailable != 0 then
    .setterItableBridge
  else if input.methodKind == 4 then
    .getDelegateItableBridge
  else
    .omitted

def routeTag : Route → UInt8
  | .omitted => 0
  | .getterItableBridge => 1
  | .getterErasedStringBridge => 2
  | .setterItableBridge => 3
  | .getDelegateItableBridge => 4

theorem get_string_return_uses_erased_bridge (input : Input)
    (hmethod : input.methodKind = 1)
    (hstring : input.implementationReturnsString ≠ 0)
    (hsignature : input.interfaceSignatureAvailable ≠ 0) :
    select input = .getterErasedStringBridge := by
  simp [select, hmethod, hstring, hsignature]

theorem invoke_string_return_uses_erased_bridge (input : Input)
    (hmethod : input.methodKind = 2)
    (hstring : input.implementationReturnsString ≠ 0)
    (hsignature : input.interfaceSignatureAvailable ≠ 0) :
    select input = .getterErasedStringBridge := by
  simp [select, hmethod, hstring, hsignature]

theorem set_requires_setter_implementation (input : Input)
    (hmethod : input.methodKind = 3)
    (hsetter : input.setterAvailable = 0) :
    select input = .omitted := by
  simp [select, hmethod, hsetter]

theorem set_uses_standard_itable_bridge (input : Input)
    (hmethod : input.methodKind = 3)
    (hsetter : input.setterAvailable ≠ 0) :
    select input = .setterItableBridge := by
  simp [select, hmethod, hsetter]

theorem get_delegate_uses_standard_itable_bridge (input : Input)
    (hmethod : input.methodKind = 4) :
    select input = .getDelegateItableBridge := by
  simp [select, hmethod]

theorem unsupported_method_is_omitted (input : Input)
    (hget : input.methodKind ≠ 1)
    (hinvoke : input.methodKind ≠ 2)
    (hset : input.methodKind ≠ 3)
    (hgetDelegate : input.methodKind ≠ 4) :
    select input = .omitted := by
  simp [select, hget, hinvoke, hset, hgetDelegate]

end ParserProofs.PropertyReferenceInterfaceRegistration
