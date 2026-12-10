import ParserProofs.JVMValueCoroutineReturnPlan

namespace ParserProofs.Runtime.JVMValueCoroutineReturnPlan

structure Input where
  isAbstract : UInt8
  hasInitialBox : UInt8
  boxIsNullable : UInt8

structure Result where
  plan : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let nullable := if input.hasInitialBox == 0 then none else some (input.boxIsNullable != 0)
  match planJVMValueCoroutineReturn (input.isAbstract != 0) nullable with
  | .preserve => ⟨0⟩
  | .markerThenUnbox => ⟨1⟩
  | .markerThenNullThenUnbox => ⟨2⟩

end ParserProofs.Runtime.JVMValueCoroutineReturnPlan
