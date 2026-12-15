namespace ParserProofs.Runtime.FunctionValueBoxParameter

structure ParameterInput where
  expectedIsErased : Bool
  boxTypeID : UInt32
  expectedTypeID : UInt32

structure ParameterResult where
  compatible : Bool

-- @describe scalar
def run (input : ParameterInput) : ParameterResult :=
  ⟨input.expectedIsErased || input.boxTypeID == input.expectedTypeID⟩

theorem matches_iff (input : ParameterInput) :
    (run input).compatible = true ↔ input.expectedIsErased = true ∨ input.boxTypeID = input.expectedTypeID := by
  simp [run]

end ParserProofs.Runtime.FunctionValueBoxParameter
