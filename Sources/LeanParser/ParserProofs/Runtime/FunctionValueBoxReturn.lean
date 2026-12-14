namespace ParserProofs.Runtime.FunctionValueBoxReturn

structure ReturnInput where
  boxIsNonNullValue : UInt8

structure ReturnResult where
  compatibleWithoutBox : UInt8
  compatibleWithBox : UInt8

-- @describe scalar
def run (input : ReturnInput) : ReturnResult :=
  if input.boxIsNonNullValue != 0 then ⟨1, 0⟩ else ⟨1, 1⟩

theorem compatible_without_box (input : ReturnInput) :
    (run input).compatibleWithoutBox = 1 := by
  unfold run
  split <;> rfl

theorem needs_adapter_with_box_iff (input : ReturnInput) :
    (run input).compatibleWithBox = 0 ↔ input.boxIsNonNullValue ≠ 0 := by
  unfold run
  split <;> simp_all

end ParserProofs.Runtime.FunctionValueBoxReturn
