import ParserProofs.JVMSequenceSuspension

namespace ParserProofs.Runtime.JVMSequenceSuspension

open ParserProofs.JVMSequenceSuspension

inductive ReceiverKind where
  | implicit
  | explicitThis
  | other
  deriving DecidableEq

structure Input where
  lambdaWords : Array UInt64
  position : UInt64
  functionReceiver : Option UInt64
  functionReceiverIsScope : Bool
  functionIsSuspend : Bool
  receiverKind : ReceiverKind
  receiverBinding : Option UInt64
  outerReceiver : Option UInt64
  dispatchReceiver : Option UInt64
  memberExtension : Bool
  scopeMember : Bool
  scopeExtension : Bool
  scopeCallable : Bool
  hasReceiverArgument : Bool
  stdlibBuilder : Bool

structure Result where
  position : Option UInt64

def receiverID (word : UInt64) : Option UInt64 :=
  if word == 0 then none else some word

-- @describe word
def run (input : Input) : Result := Id.run do
  let mut context := functionContext input.functionReceiver
    input.functionReceiverIsScope input.functionIsSuspend
  for index in [0:input.lambdaWords.size / 5] do
    let start := index * 5
    let words := input.lambdaWords
    context := enterLambda context {
      receiver := receiverID (words.getD start 0)
      receiverIsScope := words.getD (start + 1) 0 == 1
      declaredSuspend := words.getD (start + 2) 0 == 1
      suspendArgument := words.getD (start + 3) 0 == 1
      inlineArgument := words.getD (start + 4) 0 == 1
    }
  let receiver := match input.receiverKind with
    | .implicit => Receiver.implicit input.receiverBinding input.outerReceiver
        input.dispatchReceiver input.memberExtension
    | .explicitThis => Receiver.explicitThis input.receiverBinding
    | .other => Receiver.other
  let position := diagnosticPosition context {
    position := input.position
    receiver := receiver
    scopeMember := input.scopeMember
    scopeExtension := input.scopeExtension
    scopeCallable := input.scopeCallable
    hasReceiverArgument := input.hasReceiverArgument
    stdlibBuilder := input.stdlibBuilder
  }
  return ⟨position⟩

end ParserProofs.Runtime.JVMSequenceSuspension
