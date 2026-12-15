namespace ParserProofs.Runtime.FunctionValueBoxReturn

structure ReturnInput where
  boxIsNonNullValue : Bool

structure ReturnResult where
  compatibleWithoutBox : Bool
  compatibleWithBox : Bool

-- @describe scalar
def run (input : ReturnInput) : ReturnResult :=
  ⟨true, !input.boxIsNonNullValue⟩

theorem compatible_without_box (input : ReturnInput) :
    (run input).compatibleWithoutBox = true := by
  rfl

theorem needs_adapter_with_box_iff (input : ReturnInput) :
    (run input).compatibleWithBox = false ↔ input.boxIsNonNullValue = true := by
  cases h : input.boxIsNonNullValue <;> simp [run, h]

end ParserProofs.Runtime.FunctionValueBoxReturn
