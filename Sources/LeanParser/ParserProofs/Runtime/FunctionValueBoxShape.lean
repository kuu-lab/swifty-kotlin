namespace ParserProofs.Runtime.FunctionValueBoxShape

structure ShapeInput where
  boxIsSuspend : Bool
  expectedIsSuspend : Bool
  boxContextCount : UInt64
  expectedContextCount : UInt64
  boxHasReceiver : Bool
  expectedHasReceiver : Bool
  boxParameterCount : UInt64
  expectedParameterCount : UInt64

structure ShapeResult where
  compatible : Bool

-- @describe scalar
def run (input : ShapeInput) : ShapeResult :=
  ⟨input.boxIsSuspend == input.expectedIsSuspend &&
     input.boxContextCount == input.expectedContextCount &&
     input.boxHasReceiver == input.expectedHasReceiver &&
     input.boxParameterCount == input.expectedParameterCount⟩

theorem matches_iff (input : ShapeInput) :
    (run input).compatible = true ↔
      input.boxIsSuspend = input.expectedIsSuspend ∧
      input.boxContextCount = input.expectedContextCount ∧
      input.boxHasReceiver = input.expectedHasReceiver ∧
      input.boxParameterCount = input.expectedParameterCount := by
  simp only [run, Bool.and_eq_true, beq_iff_eq, and_assoc]

end ParserProofs.Runtime.FunctionValueBoxShape
