import ParserProofs.PropertyReferenceInterfaceRegistration

namespace ParserProofs.Runtime.PropertyReferenceInterfaceRegistration

structure Input where
  methodKind : UInt8
  setterAvailable : UInt8
  implementationReturnsString : UInt8
  interfaceSignatureAvailable : UInt8

structure Result where
  tag : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  { tag := ParserProofs.PropertyReferenceInterfaceRegistration.routeTag
      (ParserProofs.PropertyReferenceInterfaceRegistration.select {
        methodKind := input.methodKind
        setterAvailable := input.setterAvailable
        implementationReturnsString := input.implementationReturnsString
        interfaceSignatureAvailable := input.interfaceSignatureAvailable
      }) }

end ParserProofs.Runtime.PropertyReferenceInterfaceRegistration
