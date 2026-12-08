/- Record-shaped call application plan for the generated word binding. -/
import ParserProofs.HiltViewModel

namespace ParserProofs.Runtime.HiltViewModelCallPlan

open ParserProofs.HiltViewModel

structure Input where
  hasExplicitOwner : UInt8
  hasComposer : UInt8
  hasReifiedType : UInt8
  parameterCount : UInt64
  defaultIndex : UInt64
  maskBitWidth : UInt64

structure Result where
  apply : UInt8
  error : UInt64
  ownerSource : UInt64
  useLocalNullCheck : UInt8
  keyIsNull : UInt8
  extrasAreNull : UInt8
  defaultMask : UInt64
  defaultMaskWord : UInt64

def errorTag : CallError → UInt64
  | .none => 0
  | .missingComposerOrType => 1
  | .invalidDefaultMask => 2

def ownerTag : OwnerSource → UInt64
  | .none => 0
  | .explicit => 1
  | .local => 2

def encode (plan : CallPlan) : Result :=
  ⟨if plan.error == .none then 1 else 0,
   errorTag plan.error,
   ownerTag plan.ownerSource,
   if plan.useLocalNullCheck then 1 else 0,
   if plan.keyIsNull then 1 else 0,
   if plan.extrasAreNull then 1 else 0,
   UInt64.ofNat plan.defaultMask,
   UInt64.ofNat plan.defaultMaskWord⟩

-- @describe word
def run (input : Input) : Result :=
  encode (planCall {
    hasExplicitOwner := input.hasExplicitOwner != 0
    hasComposer := input.hasComposer != 0
    hasReifiedType := input.hasReifiedType != 0
    parameterCount := input.parameterCount.toNat
    defaultIndex := input.defaultIndex.toNat
    maskBitWidth := input.maskBitWidth.toNat
  })

end ParserProofs.Runtime.HiltViewModelCallPlan
