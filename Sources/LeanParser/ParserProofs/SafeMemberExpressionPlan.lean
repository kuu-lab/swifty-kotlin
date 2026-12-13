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
