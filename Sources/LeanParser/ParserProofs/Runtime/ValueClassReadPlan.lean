/-
Record-shaped value class read plan decision for the generated scalar binding.
-/
import ParserProofs.ValueClassReadPlan

namespace ParserProofs.Runtime.ValueClassReadPlan

structure ReadPlanInput where
  executingConstructorThis : UInt8
  valueClassReceiver : UInt8
  nullableUnderlyingReceiver : UInt8
  nullableUnderlyingRepresentation : UInt8
  primitivePayloadUnbox : UInt8
  nullableReferenceBackedReceiver : UInt8
  nonNullValueClassReceiver : UInt8
  receiverAlreadyRawPayload : UInt8

structure ReadPlanResult where
  action : UInt8
  usesZeroClassID : UInt8

private def boolOf (tag : UInt8) : Bool := tag != 0

-- @describe scalar
def run (input : ReadPlanInput) : ReadPlanResult :=
  let semantic : ParserProofs.ValueClassReadPlan.Input := {
    executingConstructorThis := boolOf input.executingConstructorThis
    valueClassReceiver := boolOf input.valueClassReceiver
    nullableUnderlyingReceiver := boolOf input.nullableUnderlyingReceiver
    nullableUnderlyingRepresentation := boolOf input.nullableUnderlyingRepresentation
    primitivePayloadUnbox := boolOf input.primitivePayloadUnbox
    nullableReferenceBackedReceiver := boolOf input.nullableReferenceBackedReceiver
    nonNullValueClassReceiver := boolOf input.nonNullValueClassReceiver
    receiverAlreadyRawPayload := boolOf input.receiverAlreadyRawPayload
  }
  let action : UInt8 := match ParserProofs.ValueClassReadPlan.readAction semantic with
    | .keepRuntimeRead => 0
    | .copyNullableUnderlyingRawPayload => 1
    | .normalizePrimitivePayload => 2
    | .unboxNullableReferenceBox => 3
    | .copyPayload => 4
  {
    action := action
    usesZeroClassID := if ParserProofs.ValueClassReadPlan.usesZeroClassID semantic then 1 else 0
  }

end ParserProofs.Runtime.ValueClassReadPlan
