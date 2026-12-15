namespace ParserProofs.Runtime.JVMTailrecDefaults

structure Input where
  hasOmittedArguments : Bool
  hasBinding : Bool
  ownerMatches : Bool

structure Result where
  eligible : Bool

def eligible (hasOmittedArguments hasBinding ownerMatches : Bool) : Bool :=
  !(hasOmittedArguments && hasBinding && !ownerMatches)

-- @describe scalar
def run (input : Input) : Result :=
  ⟨eligible input.hasOmittedArguments input.hasBinding input.ownerMatches⟩

theorem rejects_iff_inherited_omission (omitted binding matching : Bool) :
    eligible omitted binding matching = false ↔
      omitted = true ∧ binding = true ∧ matching = false := by
  cases omitted <;> cases binding <;> cases matching <;> decide

end ParserProofs.Runtime.JVMTailrecDefaults
