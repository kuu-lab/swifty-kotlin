namespace ParserProofs.Runtime.TestRunnerMethodValidation

structure Input where
  hasParameters : Bool
  hasExtensionReceiver : Bool
  hasContextReceivers : Bool
  isGeneric : Bool
  isSuspend : Bool
  returnsUnit : Bool

structure Result where
  reject : Bool

-- @describe word
def run (input : Input) : Result :=
  ⟨input.hasParameters || input.hasExtensionReceiver || input.hasContextReceivers ||
    input.isGeneric || input.isSuspend || !input.returnsUnit⟩

theorem acceptsExactlySupportedMethods (input : Input) :
    (run input).reject = false ↔
      input.hasParameters = false ∧ input.hasExtensionReceiver = false ∧
      input.hasContextReceivers = false ∧ input.isGeneric = false ∧
      input.isSuspend = false ∧ input.returnsUnit = true := by
  simp [run, Bool.or_eq_false_iff, and_assoc]

end ParserProofs.Runtime.TestRunnerMethodValidation
