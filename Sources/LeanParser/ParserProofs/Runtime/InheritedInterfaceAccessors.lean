import ParserProofs.InheritedInterfaceAccessors

namespace ParserProofs.Runtime.InheritedInterfaceAccessors

open ParserProofs.InheritedInterfaceAccessors

structure Input where
  needsGetter : UInt8
  needsSetter : UInt8
  supportsSetter : UInt8
  candidateIsMutable : UInt8
  getterMatches : UInt8
  setterMatches : UInt8

structure Result where
  needsGetter : UInt8
  needsSetter : UInt8
  isComplete : UInt8

-- @describe scalar
@[inline] def run (input : Input) : Result :=
  let (accessors, complete) := step
    ⟨input.needsGetter != 0, input.needsSetter != 0⟩
    (input.supportsSetter != 0)
    ⟨input.candidateIsMutable != 0, input.getterMatches != 0, input.setterMatches != 0⟩
  ⟨accessors.getter.toUInt8, accessors.setter.toUInt8, complete.toUInt8⟩

end ParserProofs.Runtime.InheritedInterfaceAccessors
