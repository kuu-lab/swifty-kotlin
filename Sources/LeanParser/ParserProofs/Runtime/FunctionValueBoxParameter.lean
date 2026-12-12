namespace ParserProofs.Runtime.FunctionValueBoxParameter

structure ParameterInput where
  expectedIsErased : UInt8
  boxTypeID : UInt32
  expectedTypeID : UInt32

structure ParameterResult where
  compatible : UInt8

-- @describe scalar
def run (input : ParameterInput) : ParameterResult :=
  if input.expectedIsErased != 0 || input.boxTypeID == input.expectedTypeID then ⟨1⟩ else ⟨0⟩

theorem matches_iff (input : ParameterInput) :
    (run input).compatible = 1 ↔ input.expectedIsErased ≠ 0 ∨ input.boxTypeID = input.expectedTypeID := by
  unfold run
  split <;> simp_all

end ParserProofs.Runtime.FunctionValueBoxParameter
