import ParserProofs.InheritedInterfaceAccessors

namespace ParserProofs.Runtime.InheritedInterfaceAccessors

open ParserProofs.InheritedInterfaceAccessors

structure Input where
  needsGetter : Bool
  needsSetter : Bool
  supportsSetter : Bool
  candidateIsMutable : Bool
  getterMatches : Bool
  setterMatches : Bool

structure Result where
  needsGetter : Bool
  needsSetter : Bool
  isComplete : Bool

-- @describe scalar
@[inline] def run (input : Input) : Result :=
  let (accessors, complete) := step
    ⟨input.needsGetter, input.needsSetter⟩
    input.supportsSetter
    ⟨input.candidateIsMutable, input.getterMatches, input.setterMatches⟩
  ⟨accessors.getter, accessors.setter, complete⟩

end ParserProofs.Runtime.InheritedInterfaceAccessors
