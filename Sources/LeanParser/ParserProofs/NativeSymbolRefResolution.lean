namespace ParserProofs.NativeSymbolRefResolution

inductive Candidate where
  | zero
  | parameter
  | internalFunction
  | global
  | externalFunction
  deriving DecidableEq, Repr

inductive FailureAction where
  | continueSearch
  | returnZero
  deriving DecidableEq, Repr

def select (hasParameter hasInternalFunction hasGlobal hasExternalFunction : Bool) : Candidate :=
  if hasParameter then .parameter
  else if hasInternalFunction then .internalFunction
  else if hasGlobal then .global
  else if hasExternalFunction then .externalFunction
  else .zero

def failureAction : Candidate → FailureAction
  | .internalFunction => .continueSearch
  | _ => .returnZero

theorem parameter_has_highest_priority (hasInternalFunction hasGlobal hasExternalFunction : Bool) :
    select true hasInternalFunction hasGlobal hasExternalFunction = .parameter := rfl

theorem internal_function_precedes_global_and_external (hasGlobal hasExternalFunction : Bool) :
    select false true hasGlobal hasExternalFunction = .internalFunction := rfl

theorem global_precedes_external (hasExternalFunction : Bool) :
    select false false true hasExternalFunction = .global := rfl

theorem external_function_is_last_candidate :
    select false false false true = .externalFunction := rfl

theorem unavailable_candidates_resolve_to_zero :
    select false false false false = .zero := rfl

theorem failed_internal_function_continues_search :
    failureAction .internalFunction = .continueSearch := rfl

theorem failed_global_returns_zero :
    failureAction .global = .returnZero := rfl

theorem failed_external_function_returns_zero :
    failureAction .externalFunction = .returnZero := rfl

end ParserProofs.NativeSymbolRefResolution
