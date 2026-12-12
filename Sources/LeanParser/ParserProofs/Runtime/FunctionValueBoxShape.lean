namespace ParserProofs.Runtime.FunctionValueBoxShape

structure ShapeInput where
  boxIsSuspend : UInt8
  expectedIsSuspend : UInt8
  boxContextCount : UInt64
  expectedContextCount : UInt64
  boxHasReceiver : UInt8
  expectedHasReceiver : UInt8
  boxParameterCount : UInt64
  expectedParameterCount : UInt64

structure ShapeResult where
  compatible : UInt8

-- @describe scalar
def run (input : ShapeInput) : ShapeResult :=
  if input.boxIsSuspend == input.expectedIsSuspend &&
     input.boxContextCount == input.expectedContextCount &&
     input.boxHasReceiver == input.expectedHasReceiver &&
     input.boxParameterCount == input.expectedParameterCount then ⟨1⟩ else ⟨0⟩

theorem matches_iff (input : ShapeInput) :
    (run input).compatible = 1 ↔
      input.boxIsSuspend = input.expectedIsSuspend ∧
      input.boxContextCount = input.expectedContextCount ∧
      input.boxHasReceiver = input.expectedHasReceiver ∧
      input.boxParameterCount = input.expectedParameterCount := by
  simp only [run, Bool.and_eq_true, beq_iff_eq, and_assoc]
  split <;> simp_all

end ParserProofs.Runtime.FunctionValueBoxShape
