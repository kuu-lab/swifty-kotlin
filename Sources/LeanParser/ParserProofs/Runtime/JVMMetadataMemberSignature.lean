import ParserProofs.JVMMetadataMemberSignature

namespace ParserProofs.Runtime.JVMMetadataMemberSignature

structure Input where
  flags : UInt32
  hasReceiver : UInt8

structure Result where
  eligibility : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match ParserProofs.JVMMetadataMemberSignature.eligibility input.flags (input.hasReceiver != 0) with
  | .hidden => ⟨0⟩
  | .explicitOnly => ⟨1⟩
  | .explicitOrInferred => ⟨2⟩

end ParserProofs.Runtime.JVMMetadataMemberSignature
