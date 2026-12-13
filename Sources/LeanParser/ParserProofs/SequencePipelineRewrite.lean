set_option warningAsError true

namespace ParserProofs.SequencePipelineRewrite

inductive Operation where
  | take
  | drop
  | takeWhile
  | dropWhile
  deriving DecidableEq, Repr

inductive LambdaContext where
  | unused
  | empty
  | captured
  deriving DecidableEq, Repr

structure Input where
  symbolOperation : UInt8
  calleeOperation : UInt8
  hasSymbol : Bool
  sourceBacked : Bool
  runtimeBox : Bool
  receiverIsArray : Bool
  argumentCount : UInt8
  lambdaHasCapture : Bool
  hasThrownResult : Bool
  deriving DecidableEq, Repr

structure Decision where
  operation : Option Operation
  useRuntimeBridge : Bool
  lambdaContext : LambdaContext
  forwardThrownResult : Bool
  deriving DecidableEq, Repr

def operationOfCode : UInt8 → Option Operation
  | 1 => some .take
  | 2 => some .drop
  | 3 => some .takeWhile
  | 4 => some .dropWhile
  | _ => none

def operationCode : Option Operation → UInt8
  | none => 0
  | some .take => 1
  | some .drop => 2
  | some .takeWhile => 3
  | some .dropWhile => 4

def isCountOperation : Operation → Bool
  | .take | .drop => true
  | .takeWhile | .dropWhile => false

def acceptsArity (operation : Operation) (argumentCount : UInt8) : Bool :=
  if isCountOperation operation then argumentCount == 2
  else argumentCount == 2 || argumentCount == 3

def selectOperation (input : Input) : Option Operation :=
  operationOfCode (if input.hasSymbol then input.symbolOperation else input.calleeOperation)

def plan (input : Input) : Decision :=
  let operation := selectOperation input
  let useRuntimeBridge := match operation with
    | none => false
    | some operation =>
      input.runtimeBox &&
        (!input.sourceBacked || input.runtimeBox) &&
        !input.receiverIsArray &&
        acceptsArity operation input.argumentCount
  let lambdaContext := match operation, useRuntimeBridge with
    | some .takeWhile, true => if input.lambdaHasCapture then .captured else .empty
    | some .dropWhile, true => if input.lambdaHasCapture then .captured else .empty
    | _, _ => .unused
  let forwardThrownResult :=
    useRuntimeBridge && input.hasThrownResult &&
      (operation.map isCountOperation).getD false
  { operation, useRuntimeBridge, lambdaContext, forwardThrownResult }

theorem resolved_symbol_precedes_callee_name :
    selectOperation {
      symbolOperation := 1
      calleeOperation := 2
      hasSymbol := true
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := true
    } = some .take := by decide

theorem unrelated_resolved_symbol_does_not_fall_back_to_callee :
    selectOperation {
      symbolOperation := 0
      calleeOperation := 1
      hasSymbol := true
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := true
    } = none := by decide

theorem unknown_receiver_preserves_source_call :
    (plan {
      symbolOperation := 1
      calleeOperation := 1
      hasSymbol := true
      sourceBacked := true
      runtimeBox := false
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := true
    }).useRuntimeBridge = false := by decide

theorem array_receiver_preserves_original_call :
    (plan {
      symbolOperation := 1
      calleeOperation := 1
      hasSymbol := false
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := true
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := true
    }).useRuntimeBridge = false := by decide

theorem take_requires_receiver_and_count :
    (plan {
      symbolOperation := 1
      calleeOperation := 1
      hasSymbol := false
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 3
      lambdaHasCapture := false
      hasThrownResult := true
    }).useRuntimeBridge = false := by decide

theorem predicate_accepts_default_mask_arity :
    (plan {
      symbolOperation := 3
      calleeOperation := 3
      hasSymbol := true
      sourceBacked := true
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 3
      lambdaHasCapture := true
      hasThrownResult := false
    }).useRuntimeBridge = true := by decide

theorem captured_predicate_context_is_preserved :
    (plan {
      symbolOperation := 4
      calleeOperation := 4
      hasSymbol := true
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := true
      hasThrownResult := false
    }).lambdaContext = .captured := by decide

theorem empty_predicate_context_is_zero :
    (plan {
      symbolOperation := 3
      calleeOperation := 3
      hasSymbol := true
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := false
    }).lambdaContext = .empty := by decide

theorem count_call_forwards_thrown_result :
    (plan {
      symbolOperation := 2
      calleeOperation := 2
      hasSymbol := true
      sourceBacked := true
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := true
    }).forwardThrownResult = true := by decide

theorem predicate_call_does_not_forward_creation_throw_slot :
    (plan {
      symbolOperation := 3
      calleeOperation := 3
      hasSymbol := true
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := true
      hasThrownResult := true
    }).forwardThrownResult = false := by decide

end ParserProofs.SequencePipelineRewrite
