import ParserProofs.StdlibRuntimeSupport

set_option warningAsError true

namespace ParserProofs.ValueClassReadPlan.Tests

def sampleInput : Input :=
  { executingConstructorThis := false
    valueClassReceiver := true
    nullableUnderlyingReceiver := false
    nullableUnderlyingRepresentation := false
    primitivePayloadUnbox := true
    nullableReferenceBackedReceiver := true
    nonNullValueClassReceiver := true
    receiverAlreadyRawPayload := false }

#guard usesZeroClassID { sampleInput with receiverAlreadyRawPayload := true } == true

end ParserProofs.ValueClassReadPlan.Tests
