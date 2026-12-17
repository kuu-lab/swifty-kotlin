set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.FunctionValueBoxParameter

structure ParameterInput where
  expectedIsErased : UInt8
  boxTypeID : UInt32
  expectedTypeID : UInt32

structure ParameterResult where
  compatible : UInt8

-- @describe scalar ParserProofs.Runtime.FunctionValueBoxParameter.run
def run (input : ParameterInput) : ParameterResult :=
  if input.expectedIsErased != 0 || input.boxTypeID == input.expectedTypeID then ⟨1⟩ else ⟨0⟩

theorem matches_iff (input : ParameterInput) :
    (run input).compatible = 1 ↔ input.expectedIsErased ≠ 0 ∨ input.boxTypeID = input.expectedTypeID := by
  unfold run
  split <;> simp_all

end ParserProofs.Runtime.FunctionValueBoxParameter
end

section
namespace ParserProofs.Runtime.FunctionValueBoxReturn

structure ReturnInput where
  boxIsNonNullValue : UInt8

structure ReturnResult where
  compatibleWithoutBox : UInt8
  compatibleWithBox : UInt8

-- @describe scalar ParserProofs.Runtime.FunctionValueBoxReturn.run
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
end

section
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

-- @describe scalar ParserProofs.Runtime.FunctionValueBoxShape.run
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
end
