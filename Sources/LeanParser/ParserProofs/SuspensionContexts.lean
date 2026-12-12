set_option warningAsError true

namespace ParserProofs.SuspensionContexts

/-- Facts about one nested lambda boundary, in outer-to-inner source order.
`suppliesSuspension` is a suspend function type or a suspend lambda argument;
`inheritsInline` is an inline lambda argument that transparently propagates the
current state. -/
structure LambdaFacts where
  suppliesSuspension : Bool
  inheritsInline : Bool
deriving DecidableEq, Repr

/-- One left-to-right step of the suspension-context fold. A suspend lambda
enables suspension, a non-inline non-suspend lambda disables it, and an inline
non-suspend lambda preserves the incoming state. -/
def step (allowed : Bool) (lambda : LambdaFacts) : Bool :=
  if lambda.suppliesSuspension then
    true
  else if !lambda.inheritsInline then
    false
  else
    allowed

/-- The production decision: start with the enclosing function's suspend bit
and fold every nested lambda in outer-to-inner order. -/
def allowsSuspension (functionIsSuspend : Bool) (lambdas : List LambdaFacts) : Bool :=
  lambdas.foldl step functionIsSuspend

def transparent (lambda : LambdaFacts) : Bool :=
  !lambda.suppliesSuspension && lambda.inheritsInline

theorem no_lambdas_preserve_function_state (functionIsSuspend : Bool) :
    allowsSuspension functionIsSuspend [] = functionIsSuspend := by
  cases functionIsSuspend <;> rfl

theorem suspend_step_enables (allowed : Bool) (lambda : LambdaFacts)
    (supplies : lambda.suppliesSuspension = true) :
    step allowed lambda = true := by
  simp [step, supplies]

theorem blocking_step_disables (allowed : Bool) (lambda : LambdaFacts)
    (nonSuspend : lambda.suppliesSuspension = false)
    (nonInline : lambda.inheritsInline = false) :
    step allowed lambda = false := by
  simp [step, nonSuspend, nonInline]

theorem transparent_step_preserves (allowed : Bool) (lambda : LambdaFacts)
    (isTransparent : transparent lambda = true) :
    step allowed lambda = allowed := by
  cases supplies : lambda.suppliesSuspension <;> cases inline : lambda.inheritsInline <;>
    simp [transparent, step, supplies, inline] at isTransparent ⊢

theorem transparent_lambdas_preserve_function_state
    (functionIsSuspend : Bool) (lambdas : List LambdaFacts)
    (allTransparent : ∀ lambda, lambda ∈ lambdas → transparent lambda = true) :
    allowsSuspension functionIsSuspend lambdas = functionIsSuspend := by
  induction lambdas generalizing functionIsSuspend with
  | nil => exact no_lambdas_preserve_function_state functionIsSuspend
  | cons lambda rest ih =>
      have headTransparent := allTransparent lambda (by simp)
      have restTransparent : ∀ item, item ∈ rest → transparent item = true := by
        intro item membership
        exact allTransparent item (by simp [membership])
      rw [allowsSuspension, List.foldl_cons,
        transparent_step_preserves functionIsSuspend lambda headTransparent]
      exact ih (functionIsSuspend := functionIsSuspend) restTransparent

theorem later_suspend_overrides_earlier_boundary :
    allowsSuspension false [
      { suppliesSuspension := false, inheritsInline := false },
      { suppliesSuspension := true, inheritsInline := false }
    ] = true := by native_decide

theorem later_boundary_overrides_earlier_suspend :
    allowsSuspension true [
      { suppliesSuspension := true, inheritsInline := false },
      { suppliesSuspension := false, inheritsInline := false }
    ] = false := by native_decide

theorem inline_boundary_inherits_current_state :
    allowsSuspension true [
      { suppliesSuspension := false, inheritsInline := true }
    ] = true ∧
    allowsSuspension false [
      { suppliesSuspension := false, inheritsInline := true }
    ] = false := by native_decide

end ParserProofs.SuspensionContexts
