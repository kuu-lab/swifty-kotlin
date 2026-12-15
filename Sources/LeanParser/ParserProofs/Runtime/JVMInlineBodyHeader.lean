namespace ParserProofs.Runtime.JVMInlineBodyHeader

structure Input where
  isInline : Bool
  hasAnnotations : Bool
  hasContextReceivers : Bool
  hasDefaultArgument : Bool
  hasDirectAssignment : Bool

structure Result where
  eligible : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨input.isInline && !input.hasAnnotations &&
      !input.hasContextReceivers && !input.hasDefaultArgument &&
      !input.hasDirectAssignment⟩

theorem eligible_iff (input : Input) :
    (run input).eligible = true ↔
      input.isInline = true ∧ input.hasAnnotations = false ∧ input.hasContextReceivers = false ∧
      input.hasDefaultArgument = false ∧ input.hasDirectAssignment = false := by
  cases input with
  | mk i a c d da =>
    cases i <;> cases a <;> cases c <;> cases d <;> cases da <;> decide

end ParserProofs.Runtime.JVMInlineBodyHeader
