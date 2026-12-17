set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.FunctionValueBoxParameter

structure ParameterInput where
  expectedIsErased : Bool
  boxTypeID : UInt32
  expectedTypeID : UInt32

structure ParameterResult where
  compatible : Bool

-- @describe scalar ParserProofs.Runtime.FunctionValueBoxParameter.run
def run (input : ParameterInput) : ParameterResult :=
  ⟨input.expectedIsErased || input.boxTypeID == input.expectedTypeID⟩

theorem matches_iff (input : ParameterInput) :
    (run input).compatible = true ↔ input.expectedIsErased = true ∨ input.boxTypeID = input.expectedTypeID := by
  simp [run]

end ParserProofs.Runtime.FunctionValueBoxParameter
end

section
namespace ParserProofs.Runtime.FunctionValueBoxReturn

structure ReturnInput where
  boxIsNonNullValue : Bool

structure ReturnResult where
  compatibleWithoutBox : Bool
  compatibleWithBox : Bool

-- @describe scalar ParserProofs.Runtime.FunctionValueBoxReturn.run
def run (input : ReturnInput) : ReturnResult :=
  ⟨true, !input.boxIsNonNullValue⟩

theorem compatible_without_box (input : ReturnInput) :
    (run input).compatibleWithoutBox = true := by
  rfl

theorem needs_adapter_with_box_iff (input : ReturnInput) :
    (run input).compatibleWithBox = false ↔ input.boxIsNonNullValue = true := by
  cases h : input.boxIsNonNullValue <;> simp [run, h]

end ParserProofs.Runtime.FunctionValueBoxReturn
end

section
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

-- @describe scalar ParserProofs.Runtime.FunctionValueBoxShape.run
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
end
