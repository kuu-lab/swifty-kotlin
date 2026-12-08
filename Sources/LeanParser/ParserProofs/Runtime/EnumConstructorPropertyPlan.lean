/- Fixed-width rewrite decision for the generated typed word binding. -/
import ParserProofs.EnumConstructorPropertyCall

namespace ParserProofs.Runtime.EnumConstructorPropertyPlan

open ParserProofs.EnumConstructorPropertyCall

structure Input where
  access : UInt8
  classIsEnum : Bool
  helperFound : Bool
  resultExists : Bool
  propertyTypeAvailable : Bool
  propertyType : UInt32
  anyType : UInt32
  unitType : UInt32

structure Result where
  rewrite : Bool
  useExistingResult : Bool
  resultType : UInt32

-- @describe word
def run (input : Input) : Result :=
  let plan := planRewrite (accessFromCode input.access) input.classIsEnum input.helperFound
    input.resultExists input.propertyTypeAvailable input.propertyType.toNat input.anyType.toNat input.unitType.toNat
  ⟨plan.rewrite, plan.useExistingResult, UInt32.ofNat plan.resultType⟩

end ParserProofs.Runtime.EnumConstructorPropertyPlan
