namespace ParserProofs.FunctionValueSAMWrapper

inductive Plan where
  | noWrapper
  | direct
  | nullPreserving
  deriving DecidableEq

def plan (sourceCanBeNull targetCanBeNull hasInvoke : Bool) : Plan :=
  if !hasInvoke then .noWrapper
  else if !sourceCanBeNull then .direct
  else if targetCanBeNull then .nullPreserving
  else .noWrapper

theorem no_wrapper_iff (source target invoke : Bool) :
    plan source target invoke = .noWrapper ↔
      invoke = false ∨ (source = true ∧ target = false) := by
  cases source <;> cases target <;> cases invoke <;> decide

theorem direct_iff (source target invoke : Bool) :
    plan source target invoke = .direct ↔ source = false ∧ invoke = true := by
  cases source <;> cases target <;> cases invoke <;> decide

theorem null_preserving_iff (source target invoke : Bool) :
    plan source target invoke = .nullPreserving ↔
      source = true ∧ target = true ∧ invoke = true := by
  cases source <;> cases target <;> cases invoke <;> decide

end ParserProofs.FunctionValueSAMWrapper
