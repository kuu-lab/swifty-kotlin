import ParserProofs.Runtime.JVMCallsContextRuntime

namespace ParserProofs.Tests.JVMContextScalarRouting

open ParserProofs.Runtime

example (memberExtension : Bool) :
    (JVMImplicitReceiverPlan.run ⟨memberExtension⟩).candidates =
      JVMImplicitReceiverFFI.compute memberExtension := rfl

example (input : JVMImportedContextArgumentMode.Input) :
    (JVMImportedContextArgumentMode.run input).mode =
      JVMImportedContextArgumentsFFI.compute input.contextCount input.sourceCount
        input.signatureContextCount input.signatureParameterCount input.hasReceiver
        input.hasContextMapping := rfl

#guard (JVMImplicitReceiverPlan.run ⟨false⟩).candidates == 0x04030201
#guard (JVMImplicitReceiverPlan.run ⟨true⟩).candidates == 0x040301
#guard (JVMImportedContextArgumentMode.run ⟨1, 1, 0, 2, false, false⟩).mode == 1
#guard (JVMImportedContextArgumentMode.run ⟨1, 0, 1, 1, false, false⟩).mode == 2
#guard (JVMImportedContextArgumentMode.run ⟨1, 0, 0, 0, false, false⟩).mode == 0

end ParserProofs.Tests.JVMContextScalarRouting
