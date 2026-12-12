set_option warningAsError true

namespace ParserProofs.SequenceAccumulationRewritePlan

inductive Operation where
  | reduceIndexed
  | reduceIndexedOrNull
  deriving DecidableEq, Repr

inductive ClosureEnvironment where
  | synthesizeZero
  | forwardArgument
  deriving DecidableEq, Repr

structure Plan where
  operation : Operation
  closureEnvironment : ClosureEnvironment
  deriving DecidableEq, Repr

def operationOfCode : UInt8 → Option Operation
  | 1 => some .reduceIndexed
  | 2 => some .reduceIndexedOrNull
  | _ => none

def select (isTrackedRuntimeSequence : Bool) (operationCode : UInt8) (argumentCount : Nat) : Option Plan :=
  if !isTrackedRuntimeSequence then none
  else
    match operationOfCode operationCode, argumentCount with
    | some operation, 2 => some ⟨operation, .synthesizeZero⟩
    | some operation, 3 => some ⟨operation, .forwardArgument⟩
    | _, _ => none

theorem untracked_sequence_is_preserved (operationCode : UInt8) (argumentCount : Nat) :
    select false operationCode argumentCount = none := by
  simp [select]

theorem indexed_without_environment_selects_zero :
    select true 1 2 = some ⟨.reduceIndexed, .synthesizeZero⟩ := by
  rfl

theorem indexed_with_environment_forwards_argument :
    select true 1 3 = some ⟨.reduceIndexed, .forwardArgument⟩ := by
  rfl

theorem indexed_or_null_without_environment_selects_zero :
    select true 2 2 = some ⟨.reduceIndexedOrNull, .synthesizeZero⟩ := by
  rfl

theorem indexed_or_null_with_environment_forwards_argument :
    select true 2 3 = some ⟨.reduceIndexedOrNull, .forwardArgument⟩ := by
  rfl

theorem unsupported_operation_is_preserved (argumentCount : Nat) :
    select true 0 argumentCount = none := by
  simp [select, operationOfCode]

theorem unsupported_arity_is_preserved (operationCode : UInt8) :
    select true operationCode 4 = none := by
  simp [select]

end ParserProofs.SequenceAccumulationRewritePlan
