import ParserProofs.ValueClassReadPlan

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

#guard readAction sampleInput == .normalizePrimitivePayload
#guard readAction { sampleInput with nullableUnderlyingRepresentation := true } == .copyNullableUnderlyingRawPayload
#guard readAction { sampleInput with primitivePayloadUnbox := false } == .unboxNullableReferenceBox
#guard readAction { sampleInput with primitivePayloadUnbox := false, nullableReferenceBackedReceiver := false } == .copyPayload
#guard readAction { sampleInput with executingConstructorThis := true } == .keepRuntimeRead
#guard readAction { sampleInput with valueClassReceiver := false } == .keepRuntimeRead
#guard readAction { sampleInput with nullableUnderlyingReceiver := true } == .keepRuntimeRead
#guard usesZeroClassID { sampleInput with receiverAlreadyRawPayload := true } == true
#guard usesZeroClassID sampleInput == false
#guard marksRawPayload { sampleInput with primitivePayloadUnbox := false, nullableReferenceBackedReceiver := false } == true

end ParserProofs.ValueClassReadPlan.Tests
