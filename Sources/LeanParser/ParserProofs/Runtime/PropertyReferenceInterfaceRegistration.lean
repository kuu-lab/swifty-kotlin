import ParserProofs.PropertyReferenceInterfaceRegistration

namespace ParserProofs.Runtime.PropertyReferenceInterfaceRegistration

structure Input where
  methodKind : UInt8
  setterAvailable : Bool
  implementationReturnsString : Bool
  interfaceSignatureAvailable : Bool

structure Result where
  route : ParserProofs.PropertyReferenceInterfaceRegistration.Route

-- @describe scalar
def run (input : Input) : Result :=
  ⟨ParserProofs.PropertyReferenceInterfaceRegistration.select {
    methodKind := input.methodKind
    setterAvailable := if input.setterAvailable then 1 else 0
    implementationReturnsString := if input.implementationReturnsString then 1 else 0
    interfaceSignatureAvailable := if input.interfaceSignatureAvailable then 1 else 0
  }⟩

end ParserProofs.Runtime.PropertyReferenceInterfaceRegistration
