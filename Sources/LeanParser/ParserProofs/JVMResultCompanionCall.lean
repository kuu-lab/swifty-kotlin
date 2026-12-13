/-! Pure planning for JVM lowering of Kotlin Result companion calls. -/
namespace ParserProofs.JVMResultCompanionCall

inductive Lowering where
  | passThrough
  | successCarrier
  | successBoxed
  | failureCarrier
  | failureBoxed
  deriving DecidableEq, Repr

structure Input where
  ownerName : List UInt8
  calleeName : List UInt8
  isResolved : Bool
  isUserDeclaration : Bool
  argumentCount : Nat
  stdlibOnly : Bool

structure Decision where
  lowering : Lowering

def Decision.argumentEvaluationCount (decision : Decision) : UInt8 :=
  if decision.lowering == .passThrough then 0 else 1

private def passThrough : Decision := ⟨.passThrough⟩

/-- Selects the ABI path without evaluating any call arguments. -/
def decide (input : Input) : Decision :=
  if !input.isResolved || input.isUserDeclaration ||
      input.ownerName != "kotlin/Result$Companion".toUTF8.toList || input.argumentCount != 1 then
    passThrough
  else if input.calleeName == "success".toUTF8.toList then
    ⟨if input.stdlibOnly then .successBoxed else .successCarrier⟩
  else if input.calleeName == "failure".toUTF8.toList then
    ⟨if input.stdlibOnly then .failureBoxed else .failureCarrier⟩
  else
    passThrough

theorem passThrough_evaluates_no_arguments (input : Input)
    (selected : (decide input).lowering = .passThrough) :
    (decide input).argumentEvaluationCount = 0 := by
  simp [Decision.argumentEvaluationCount, selected]

theorem lowered_call_evaluates_one_argument (input : Input)
    (selected : (decide input).lowering ≠ .passThrough) :
    (decide input).argumentEvaluationCount = 1 := by
  simp [Decision.argumentEvaluationCount, selected]

end ParserProofs.JVMResultCompanionCall
