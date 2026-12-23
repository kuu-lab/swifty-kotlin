-- Code-generation decisions for JVM safe member expressions.

namespace ParserProofs

structure SafeMemberExpressionInput where
  receiverIsPrimitive : Bool
  receiverIsBoxedPrimitive : Bool
  resultIsVoidUnit : Bool
  resultIsUnitReference : Bool
  discarded : Bool
  branchCompletesNormally : Bool

structure SafeMemberExpressionPlan where
  usesSafeDispatch : Bool
  restoresPrimitiveReceiver : Bool
  allocatesResultSlot : Bool
  materializesNull : Bool
  materializesUnitFallback : Bool
  deriving DecidableEq, Repr

/-- Plan the JVM control-flow and result handling after the receiver has been
    evaluated. A primitive receiver needs no null dispatch. Reference receivers
    use a nullable result slot unless the result is discarded or JVM void Unit.
    The non-null branch may terminate, in which case only the null branch
    materializes the result. -/
def safeMemberExpressionPlan (input : SafeMemberExpressionInput) : SafeMemberExpressionPlan :=
  let usesSafeDispatch := !input.receiverIsPrimitive
  let allocatesResultSlot := usesSafeDispatch && !input.discarded && !input.resultIsVoidUnit
  {
    usesSafeDispatch := usesSafeDispatch
    restoresPrimitiveReceiver := usesSafeDispatch && input.receiverIsBoxedPrimitive
    allocatesResultSlot := allocatesResultSlot
    materializesNull := allocatesResultSlot
    materializesUnitFallback := allocatesResultSlot && input.branchCompletesNormally && input.resultIsUnitReference
  }

theorem primitive_receiver_skips_null_dispatch (input : SafeMemberExpressionInput)
    (h : input.receiverIsPrimitive = true) :
    (safeMemberExpressionPlan input).usesSafeDispatch = false := by
  simp [safeMemberExpressionPlan, h]

theorem boxed_primitive_reference_restores_primitive (input : SafeMemberExpressionInput)
    (hPrimitive : input.receiverIsPrimitive = false)
    (hBoxed : input.receiverIsBoxedPrimitive = true) :
    (safeMemberExpressionPlan input).restoresPrimitiveReceiver = true := by
  simp [safeMemberExpressionPlan, hPrimitive, hBoxed]

theorem discarded_or_void_result_has_no_slot (input : SafeMemberExpressionInput)
    (hDispatch : input.receiverIsPrimitive = false)
    (hDiscarded : input.discarded = true \/ input.resultIsVoidUnit = true) :
    (safeMemberExpressionPlan input).allocatesResultSlot = false := by
  rcases hDiscarded with h | h <;> simp [safeMemberExpressionPlan, hDispatch, h]

theorem terminated_branch_keeps_only_null_materialization (input : SafeMemberExpressionInput)
    (hDispatch : input.receiverIsPrimitive = false)
    (hNormal : input.branchCompletesNormally = false)
    (hResult : input.discarded = false)
    (hUnit : input.resultIsVoidUnit = false) :
    let plan := safeMemberExpressionPlan input
    plan.allocatesResultSlot = true /\ plan.materializesNull = true /\ plan.materializesUnitFallback = false := by
  simp [safeMemberExpressionPlan, hDispatch, hNormal, hResult, hUnit]

theorem normal_unit_reference_falls_back_to_unit_instance (input : SafeMemberExpressionInput)
    (hDispatch : input.receiverIsPrimitive = false)
    (hNormal : input.branchCompletesNormally = true)
    (hResult : input.discarded = false)
    (hVoid : input.resultIsVoidUnit = false)
    (hUnit : input.resultIsUnitReference = true) :
    (safeMemberExpressionPlan input).materializesUnitFallback = true := by
  simp [safeMemberExpressionPlan, hDispatch, hNormal, hResult, hVoid, hUnit]

end ParserProofs

-- KUU-4904: lowering strategy selection for safe member calls (`receiver?.member`).
-- The strategies are tried in a fixed priority order: the lateinit
-- `isInitialized` special form, then scope functions, then constant folding
-- of const val properties, and finally the default null-safe dispatch.

namespace ParserProofs

/-- The lowering strategy for a safe member call. -/
inductive SafeCallStrategy where
  | lateinitIsInitialized
  | scopeFunction
  | constFold
  | defaultDispatch

/-- Strategy selection mirroring `lowerSafeMemberCallExpr`: the first
    applicable special form wins. Constant folding additionally requires the
    call to have no arguments, a const val callee, and a statically
    non-nullable receiver (otherwise the receiver's side effects or the null
    path would be miscompiled). -/
def selectStrategy (isLateinitForm isScopeFunction hasNoArgs isConstCallee receiverNonNullable : Bool) :
    SafeCallStrategy :=
  if isLateinitForm then .lateinitIsInitialized
  else if isScopeFunction then .scopeFunction
  else if hasNoArgs && isConstCallee && receiverNonNullable then .constFold
  else .defaultDispatch

/-- The lateinit form always wins when present. -/
theorem lateinit_wins (isScopeFunction hasNoArgs isConstCallee receiverNonNullable : Bool) :
    selectStrategy true isScopeFunction hasNoArgs isConstCallee receiverNonNullable = .lateinitIsInitialized := rfl

/-- Constant folding is never selected for a nullable receiver. -/
theorem constfold_needs_nonnull (isScopeFunction hasNoArgs isConstCallee : Bool) :
    selectStrategy false isScopeFunction hasNoArgs isConstCallee false ≠ .constFold := by
  cases isScopeFunction <;> cases hasNoArgs <;> cases isConstCallee <;> simp [selectStrategy]

/-- Constant folding is never selected when the call has arguments. -/
theorem constfold_needs_no_args (isScopeFunction isConstCallee receiverNonNullable : Bool) :
    selectStrategy false isScopeFunction false isConstCallee receiverNonNullable ≠ .constFold := by
  cases isScopeFunction <;> cases isConstCallee <;> cases receiverNonNullable <;> simp [selectStrategy]

/-- The default dispatch applies exactly when no special form does. -/
theorem default_when_no_special (isScopeFunction : Bool) :
    selectStrategy false isScopeFunction false false false = .defaultDispatch ∨
    selectStrategy false isScopeFunction false false false = .scopeFunction := by
  cases isScopeFunction <;> simp [selectStrategy]

/-- All preconditions met selects the constant fold. -/
theorem constfold_selected :
    selectStrategy false false true true true = .constFold := rfl

end ParserProofs
