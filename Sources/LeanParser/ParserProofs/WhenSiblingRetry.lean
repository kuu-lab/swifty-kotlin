namespace ParserProofs.WhenSiblingRetry

def isSibling (isError isNothing : Bool) : Bool :=
  !isError && !isNothing

def enabled (hasExpectedType : Bool) : Bool :=
  !hasExpectedType

def expectation (siblingCount : Nat) (includesCurrent : Bool) : UInt8 :=
  if siblingCount <= (if includesCurrent then 1 else 0) then 0
  else if includesCurrent then 2
  else 1

def attempts (wasError conforms hasErrors : Bool) : UInt8 :=
  if wasError then 1
  else if !conforms then 2
  else if hasErrors then 1
  else 0

def restore (adopted hasRemovedErrors : Bool) : Bool :=
  !adopted && hasRemovedErrors

theorem skips_contextual_retry : enabled true = false := rfl

theorem excludes_error_and_nothing (b : Bool) :
    isSibling true b = false ∧ isSibling b true = false := by
  cases b <;> decide

theorem expectation_falls_back_without_others :
    expectation 0 false = 0 ∧ expectation 1 true = 0 := by decide

theorem retry_on_residual_errors : attempts false true true = 1 := rfl

theorem never_restores_after_adoption (b : Bool) : restore true b = false := rfl

theorem restores_removed_errors_after_all_attempts_fail : restore false true = true := rfl

end ParserProofs.WhenSiblingRetry
