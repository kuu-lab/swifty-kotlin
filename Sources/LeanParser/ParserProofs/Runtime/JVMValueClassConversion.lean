import ParserProofs.ValueClassConversionPlans

namespace ParserProofs.Runtime.JVMValueClassConversion

structure Input where
  sameType : UInt8
  sourceHasCarrier : UInt8
  targetHasCarrier : UInt8
  sourceNullable : UInt8
  targetNullable : UInt8

structure Result where
  code : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let decision := ParserProofs.JVMValueClassConversion.plan
    (input.sameType != 0) (input.sourceHasCarrier != 0) (input.targetHasCarrier != 0)
    (input.sourceNullable != 0) (input.targetNullable != 0)
  ⟨match decision with
   | .identity => 0
   | .box false => 1
   | .box true => 2
   | .unbox false => 3
   | .unbox true => 4
   | .ordinary => 5⟩

end ParserProofs.Runtime.JVMValueClassConversion
