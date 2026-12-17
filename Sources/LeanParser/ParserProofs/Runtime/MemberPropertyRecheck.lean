import ParserProofs.MemberPropertyToTransform

namespace ParserProofs.Runtime.MemberPropertyRecheck

structure Input where
  hasGetter : Bool
  hasInitializer : Bool
  hasDelegate : Bool
  hasBackingField : Bool
  hasNestedClasses : Bool

structure Result where
  recheck : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨ParserProofs.MemberPropertyRecheck.needsRecheck
      input.hasGetter input.hasInitializer input.hasDelegate
      input.hasBackingField input.hasNestedClasses⟩

end ParserProofs.Runtime.MemberPropertyRecheck
