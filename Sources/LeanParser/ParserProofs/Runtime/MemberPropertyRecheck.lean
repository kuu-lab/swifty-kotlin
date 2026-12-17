import ParserProofs.MemberPropertyToTransform

namespace ParserProofs.Runtime.MemberPropertyRecheck

structure Input where
  hasGetter : UInt8
  hasInitializer : UInt8
  hasDelegate : UInt8
  hasBackingField : UInt8
  hasNestedClasses : UInt8

structure Result where
  recheck : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if ParserProofs.MemberPropertyRecheck.needsRecheck
      (input.hasGetter != 0) (input.hasInitializer != 0) (input.hasDelegate != 0)
      (input.hasBackingField != 0) (input.hasNestedClasses != 0) then 1 else 0⟩

end ParserProofs.Runtime.MemberPropertyRecheck
