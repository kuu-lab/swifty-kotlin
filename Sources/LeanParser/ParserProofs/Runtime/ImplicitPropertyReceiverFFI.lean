import ParserProofs.ImplicitPropertyReceiver

set_option warningAsError true

namespace ParserProofs.Runtime.ImplicitPropertyReceiverFFI

open ParserProofs.ImplicitPropertyReceiver

private def candidateCode : Candidate → UInt8
  | .backingFieldOwner => 0
  | .extensionReceiver => 1
  | .nominalOwner => 2
  | .capturedOwner => 3
  | .capturedSubtype => 4
  | .objectLiteralCapture => 5
  | .inheritedCompanion => 6
  | .activeReceiver => 7

@[extern "kswiftk_lean_probe_implicit_property_receiver"]
opaque probe (context : USize) (candidate : UInt8) : IO Bool

@[export kswiftk_lean_implicit_property_receiver_select]
def selectReceiver (context : USize) : IO UInt64 := do
  let selection ← select fun candidate => probe context (candidateCode candidate)
  return if selection.isSome then 1 else 0

end ParserProofs.Runtime.ImplicitPropertyReceiverFFI
