namespace ParserProofs.Runtime.EnumHashCode

structure Input where
  enumHashCodeName : UInt8
  anyHashCodeLink : UInt8
  hasFirstArgument : UInt8
  receiver : UInt32
  firstArgument : UInt32
  enumClass : UInt8
  nonNullClass : UInt8
  classID : UInt64

structure Result where
  emit : UInt8

def eligible (input : Input) : Bool :=
  input.enumHashCodeName == 1 && input.anyHashCodeLink == 1 &&
  input.hasFirstArgument == 1 && input.receiver == input.firstArgument &&
  input.enumClass == 1 && input.nonNullClass == 1 && input.classID != 0

-- @describe scalar
def run (input : Input) : Result :=
  if eligible input then ⟨1⟩ else ⟨0⟩

theorem emit_iff (input : Input) :
    (run input).emit = 1 ↔
      input.enumHashCodeName = 1 ∧ input.anyHashCodeLink = 1 ∧
      input.hasFirstArgument = 1 ∧ input.receiver = input.firstArgument ∧
      input.enumClass = 1 ∧ input.nonNullClass = 1 ∧ input.classID ≠ 0 := by
  unfold run
  split <;> simp_all [eligible, and_assoc]

end ParserProofs.Runtime.EnumHashCode
