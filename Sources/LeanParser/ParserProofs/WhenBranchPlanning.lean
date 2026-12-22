/-! Pure decisions for typing and joining Kotlin when branches. -/

section
set_option warningAsError true

namespace ParserProofs

def initializationBranchMask (isExhaustive : Bool) (branchCompletes : List Bool) : List Bool :=
  branchCompletes.map fun completes => isExhaustive && completes

def includesIncomingState (isExhaustive : Bool) : Bool :=
  !isExhaustive

def resultIsUnit (isExhaustive isStatementContext : Bool) : Bool :=
  !isExhaustive && isStatementContext

def localInitializedAtJoin
    (isExhaustive : Bool) (branchCompletes evidence : List Bool) : Bool :=
  isExhaustive &&
    branchCompletes.length == evidence.length &&
    branchCompletes.any id &&
    (List.zip branchCompletes evidence).all fun branch => !branch.1 || branch.2

theorem exhaustive_initializes_all_completing_branches (branches : List Bool) :
    initializationBranchMask true branches = branches := by
  simp [initializationBranchMask]

theorem nonexhaustive_initializes_no_branches (branches : List Bool) :
    initializationBranchMask false branches = branches.map fun _ => false := by
  simp [initializationBranchMask]

theorem terminal_branch_is_not_an_initialization_target (isExhaustive : Bool) :
    initializationBranchMask isExhaustive [false] = [false] := by
  cases isExhaustive <;> rfl

theorem incoming_state_is_included_iff_nonexhaustive (isExhaustive : Bool) :
    includesIncomingState isExhaustive = !isExhaustive := rfl

theorem unit_result_iff_nonexhaustive_statement
    (isExhaustive isStatementContext : Bool) :
    resultIsUnit isExhaustive isStatementContext = true ↔
      isExhaustive = false ∧ isStatementContext = true := by
  cases isExhaustive <;> cases isStatementContext <;> simp [resultIsUnit]

theorem terminal_branch_does_not_defeat_initialization :
    localInitializedAtJoin true [true, false] [true, false] = true := by
  decide

theorem every_completing_branch_must_initialize :
    localInitializedAtJoin true [true, true] [true, false] = false := by
  decide

theorem nonexhaustive_branch_does_not_initialize_local :
    localInitializedAtJoin false [true] [true] = false := by
  decide

theorem no_completing_branches_do_not_initialize_local :
    localInitializedAtJoin true [false, false] [true, true] = false := by
  decide

theorem mismatched_evidence_does_not_initialize_local :
    localInitializedAtJoin true [true, true] [true] = false := by
  decide

end ParserProofs
end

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
