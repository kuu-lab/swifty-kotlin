namespace ParserProofs.Runtime.JVMInlineBodyHeader

structure Input where
  isInline : UInt8
  hasAnnotations : UInt8
  hasContextReceivers : UInt8
  hasDefaultArgument : UInt8
  hasDirectAssignment : UInt8

structure Result where
  eligible : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  if input.isInline != 0 && input.hasAnnotations == 0 &&
      input.hasContextReceivers == 0 && input.hasDefaultArgument == 0 &&
      input.hasDirectAssignment == 0 then ⟨1⟩ else ⟨0⟩

theorem eligible_iff (input : Input) :
    (run input).eligible = 1 ↔
      input.isInline ≠ 0 ∧ input.hasAnnotations = 0 ∧ input.hasContextReceivers = 0 ∧
      input.hasDefaultArgument = 0 ∧ input.hasDirectAssignment = 0 := by
  unfold run
  split <;> simp_all [and_assoc]

end ParserProofs.Runtime.JVMInlineBodyHeader
