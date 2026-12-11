/- Typed word-ABI bridge for one implicit-receiver compatibility step. -/
import ParserProofs.ImplicitReceiverNullability
import ParserProofs.GeneratedEnumCodes

namespace ParserProofs.Runtime.ImplicitReceiverNullabilityCompatibility

open ParserProofs.ImplicitReceiverNullability

structure Input where
  stage : UInt8
  callSiteNullability : UInt8
  subtypeMatch : Bool
  declaredIsTypeParam : Bool
  boundsExhausted : Bool
  boundNullability : UInt8

structure Result where
  action : UInt8

def decodeNullability : UInt8 → ParserProofs.Nullability
  | tag =>
    if tag.toNat == ParserProofs.GeneratedEnumCodes.nullabilityNonNull then .nonNull
    else if tag.toNat == ParserProofs.GeneratedEnumCodes.nullabilityNullable then .nullable
    else .platformType

def decodeStage : UInt8 → CompatStage
  | 1 => .subtype
  | 2 => .typeParamShape
  | 3 => .bounds
  | _ => .initial

def encodeAction : CompatAction → UInt8
  | .compatible => 0
  | .incompatible => 1
  | .needSubtype => 2
  | .needTypeParamShape => 3
  | .needBoundNullability => 4

-- @describe word
def run (input : Input) : Result :=
  let facts : CompatFacts := {
    callSiteNullability := decodeNullability input.callSiteNullability
    subtypeMatch := input.subtypeMatch
    declaredIsTypeParam := input.declaredIsTypeParam
    boundsExhausted := input.boundsExhausted
    boundNullability := decodeNullability input.boundNullability
  }
  ⟨encodeAction (compatActionAtStage (decodeStage input.stage) facts)⟩

end ParserProofs.Runtime.ImplicitReceiverNullabilityCompatibility
