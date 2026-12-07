import ParserProofs.JVMImportedContextArguments

namespace ParserProofs.Runtime.JVMImportedContextArgumentsFFI

open ParserProofs.JVMImportedContextArguments

@[export kswiftk_lean_jvm_imported_context_arguments_compute]
def compute (contextCount sourceCount signatureContextCount signatureParameterCount : UInt64)
    (hasReceiver hasContextMapping : Bool) : UInt8 :=
  let signature : Signature :=
    ⟨signatureContextCount.toNat, signatureParameterCount.toNat, hasContextMapping⟩
  match classify contextCount.toNat sourceCount.toNat hasReceiver signature with
  | .invalid => 0
  | .explicit => 1
  | .implicit => 2

end ParserProofs.Runtime.JVMImportedContextArgumentsFFI
