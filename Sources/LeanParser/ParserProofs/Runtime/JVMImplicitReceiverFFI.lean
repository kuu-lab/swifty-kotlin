import ParserProofs.JVMImplicitReceiver

namespace ParserProofs.Runtime.JVMImplicitReceiverFFI

open ParserProofs.JVMImplicitReceiver

private def sourceByte : Source → UInt32
  | .contextual => 1
  | .outer => 2
  | .extensionValue => 3
  | .thisValue => 4

@[export kswiftk_lean_jvm_implicit_receiver_compute]
def compute (memberExtension : Bool) : UInt32 :=
  (candidates memberExtension).foldr (fun source remaining => sourceByte source ||| (remaining <<< 8)) 0

end ParserProofs.Runtime.JVMImplicitReceiverFFI
