import ParserProofs.PropertyReferenceLoweringPlans

namespace ParserProofs.Runtime.PropertyReferenceGetterRoute

structure Input where
  cachedVirtualThunk : Bool
  virtualGetterAvailable : Bool
  sourceGetterAvailable : Bool
  externalGetterAvailable : Bool

structure Result where
  route : ParserProofs.PropertyReferenceGetterRoute

-- @describe scalar
def run (input : Input) : Result :=
  ⟨ParserProofs.selectPropertyReferenceGetter {
    cachedVirtualThunk := if input.cachedVirtualThunk then 1 else 0
    virtualGetterAvailable := if input.virtualGetterAvailable then 1 else 0
    sourceGetterAvailable := if input.sourceGetterAvailable then 1 else 0
    externalGetterAvailable := if input.externalGetterAvailable then 1 else 0
  }⟩

end ParserProofs.Runtime.PropertyReferenceGetterRoute
