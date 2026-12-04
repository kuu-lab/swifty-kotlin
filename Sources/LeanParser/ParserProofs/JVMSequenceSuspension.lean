set_option warningAsError true

namespace ParserProofs.JVMSequenceSuspension

structure Context where
  currentThis : Option UInt64 := none
  restricted : Option UInt64 := none
  deriving DecidableEq

structure Frame where
  receiver : Option UInt64
  receiverIsScope : Bool
  declaredSuspend : Bool
  suspendArgument : Bool
  inlineArgument : Bool

def functionContext (receiver : Option UInt64) (receiverIsScope isSuspend : Bool) : Context :=
  ⟨receiver, if receiverIsScope && isSuspend then receiver else none⟩

def enterLambda (context : Context) (frame : Frame) : Context :=
  let restricted :=
    if frame.declaredSuspend || frame.suspendArgument then
      if frame.receiverIsScope then frame.receiver else none
    else if frame.inlineArgument then context.restricted
    else none
  ⟨frame.receiver.or context.currentThis, restricted⟩

inductive Receiver where
  | implicit (extensionReceiver outer dispatch : Option UInt64) (memberExtension : Bool)
  | explicitThis (binding : Option UInt64)
  | other

def resolveReceiver (context : Context) : Receiver → Option UInt64
  | .implicit extensionReceiver outer dispatch memberExtension =>
    extensionReceiver.or ((if memberExtension then none else outer.or dispatch).or context.currentThis)
  | .explicitThis binding => binding.or context.currentThis
  | .other => none

structure Call where
  position : UInt64
  receiver : Receiver
  scopeMember : Bool := false
  scopeExtension : Bool := false
  scopeCallable : Bool := false
  hasReceiverArgument : Bool := false
  stdlibBuilder : Bool := false

def diagnosticPosition (context : Context) (call : Call) : Option UInt64 :=
  let scopeCall := call.scopeMember || call.scopeExtension || call.scopeCallable
  if call.stdlibBuilder || (call.scopeCallable && call.hasReceiverArgument) ||
      (!scopeCall && context.restricted.isNone) ||
      (scopeCall && context.restricted.isSome &&
        resolveReceiver context call.receiver == context.restricted) then none
  else some call.position

theorem inline_lambda_preserves_restriction
    (context : Context) (receiver : Option UInt64) (scope : Bool) :
    (enterLambda context ⟨receiver, scope, false, false, true⟩).restricted = context.restricted := rfl

theorem suspend_lambda_rebinds_restriction
    (context : Context) (receiver : Option UInt64) (inlineArgument : Bool) :
    (enterLambda context ⟨receiver, true, true, false, inlineArgument⟩).restricted = receiver := rfl

theorem ordinary_lambda_clears_restriction
    (context : Context) (receiver : Option UInt64) (scope : Bool) :
    (enterLambda context ⟨receiver, scope, false, false, false⟩).restricted = none := rfl

theorem diagnostic_refers_to_call (context : Context) (call : Call) (position : UInt64)
    (reported : diagnosticPosition context call = some position) : position = call.position := by
  simp only [diagnosticPosition] at reported
  split at reported
  · contradiction
  exact (Option.some.inj reported).symm

end ParserProofs.JVMSequenceSuspension
