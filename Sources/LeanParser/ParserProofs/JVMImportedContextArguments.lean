namespace ParserProofs.JVMImportedContextArguments

structure Signature where
  contextCount : Nat
  parameterCount : Nat
  hasContextMapping : Bool

inductive Mode where
  | invalid
  | explicit
  | implicit
  deriving DecidableEq

def classify (contextCount sourceCount : Nat) (hasReceiver : Bool) (signature : Signature) : Mode :=
  if signature.contextCount = 0 then
    if signature.parameterCount = sourceCount + contextCount + (if hasReceiver then 1 else 0) then
      .explicit
    else
      .invalid
  else if signature.contextCount = contextCount ∧ signature.hasContextMapping = false then
    .implicit
  else
    .invalid

theorem explicit_iff (contextCount sourceCount : Nat) (hasReceiver : Bool) (signature : Signature) :
    classify contextCount sourceCount hasReceiver signature = .explicit ↔
      signature.contextCount = 0 ∧
        signature.parameterCount = sourceCount + contextCount + (if hasReceiver then 1 else 0) := by
  by_cases zero : signature.contextCount = 0 <;>
    by_cases arity : signature.parameterCount = sourceCount + contextCount + (if hasReceiver then 1 else 0) <;>
    by_cases compatible : signature.contextCount = contextCount ∧ signature.hasContextMapping = false <;>
    simp only [classify, zero, arity, compatible, ite_true, ite_false] <;> simp_all

theorem implicit_iff (contextCount sourceCount : Nat) (hasReceiver : Bool) (signature : Signature) :
    classify contextCount sourceCount hasReceiver signature = .implicit ↔
      signature.contextCount ≠ 0 ∧ signature.contextCount = contextCount ∧
        signature.hasContextMapping = false := by
  by_cases zero : signature.contextCount = 0 <;>
    by_cases arity : signature.parameterCount = sourceCount + contextCount + (if hasReceiver then 1 else 0) <;>
    by_cases compatible : signature.contextCount = contextCount ∧ signature.hasContextMapping = false <;>
    simp only [classify, zero, arity, compatible, ite_true, ite_false] <;> simp_all

end ParserProofs.JVMImportedContextArguments
