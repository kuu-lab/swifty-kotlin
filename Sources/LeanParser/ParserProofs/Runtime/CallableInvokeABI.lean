/-
Record-shaped callable invoke ABI decision for the generated scalar binding.
-/
import ParserProofs.CallableInvokeABI

namespace ParserProofs.Runtime.CallableInvokeABI

structure InvokeInput where
  contextReceiverCount : UInt64
  valueParameterCount : UInt64
  hasExtensionReceiver : UInt8
  isSuspend : UInt8

structure InvokeResult where
  family : UInt8
  arity : UInt8

private def encodeSelection : ParserProofs.CallableInvokeABI.InvokeSelection → InvokeResult
  | .fallback => ⟨0, 0⟩
  | .regular arity => ⟨1, UInt8.ofNat arity⟩
  | .suspend arity => ⟨2, UInt8.ofNat arity⟩

-- @describe scalar
def run (input : InvokeInput) : InvokeResult :=
  encodeSelection (ParserProofs.CallableInvokeABI.selectInvokeABI {
    contextReceiverCount := input.contextReceiverCount.toNat
    valueParameterCount := input.valueParameterCount.toNat
    hasExtensionReceiver := input.hasExtensionReceiver != 0
    isSuspend := input.isSuspend != 0
  })

end ParserProofs.Runtime.CallableInvokeABI
