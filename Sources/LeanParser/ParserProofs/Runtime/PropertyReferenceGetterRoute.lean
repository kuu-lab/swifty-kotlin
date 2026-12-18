import ParserProofs.PropertyReferenceGetterRoute

namespace ParserProofs.Runtime.PropertyReferenceGetterRoute

structure Input where
  cachedVirtualThunk : UInt8
  virtualGetterAvailable : UInt8
  sourceGetterAvailable : UInt8
  externalGetterAvailable : UInt8

structure Result where
  tag : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let route := ParserProofs.selectPropertyReferenceGetter {
    cachedVirtualThunk := input.cachedVirtualThunk
    virtualGetterAvailable := input.virtualGetterAvailable
    sourceGetterAvailable := input.sourceGetterAvailable
    externalGetterAvailable := input.externalGetterAvailable
  }
  match route with
  | .virtualThunk => ⟨0⟩
  | .sourceGetter => ⟨1⟩
  | .externalGetter => ⟨2⟩
  | .missing => ⟨3⟩

end ParserProofs.Runtime.PropertyReferenceGetterRoute
