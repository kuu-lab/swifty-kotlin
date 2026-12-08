namespace ParserProofs.Runtime.JVMTailrecDefaults

structure Input where
  hasOmittedArguments : UInt8
  hasBinding : UInt8
  ownerMatches : UInt8

structure Result where
  eligible : UInt8

def eligible (hasOmittedArguments hasBinding ownerMatches : Bool) : Bool :=
  !(hasOmittedArguments && hasBinding && !ownerMatches)

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if eligible (input.hasOmittedArguments != 0) (input.hasBinding != 0) (input.ownerMatches != 0)
    then 1 else 0⟩

theorem rejects_iff_inherited_omission (omitted binding matching : Bool) :
    eligible omitted binding matching = false ↔
      omitted = true ∧ binding = true ∧ matching = false := by
  cases omitted <;> cases binding <;> cases matching <;> decide

end ParserProofs.Runtime.JVMTailrecDefaults
