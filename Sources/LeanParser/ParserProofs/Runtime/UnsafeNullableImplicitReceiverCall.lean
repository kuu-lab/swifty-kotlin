/- Typed word-ABI bridge for one unsafe nullable implicit-receiver call step. -/
import ParserProofs.ImplicitReceiverNullability
import ParserProofs.GeneratedEnumCodes

namespace ParserProofs.Runtime.UnsafeNullableImplicitReceiverCall

open ParserProofs.ImplicitReceiverNullability

structure Input where
  stage : UInt8
  supplyingNullability : UInt8
  hasSignature : Bool
  hasDeclaredReceiver : Bool
  compatible : Bool
  isMemberExtension : Bool
  hasName : Bool
  nameClass : UInt8
  argCount : UInt64

structure Result where
  action : UInt8

def decodeNullability : UInt8 → ParserProofs.Nullability
  | tag =>
    if tag.toNat == ParserProofs.GeneratedEnumCodes.nullabilityNonNull then .nonNull
    else if tag.toNat == ParserProofs.GeneratedEnumCodes.nullabilityNullable then .nullable
    else .platformType

def decodeStage : UInt8 → UnsafeStage
  | 1 => .afterSignature
  | 2 => .afterCompat
  | _ => .initial

def decodeNameClass : UInt8 → NameClass
  | 1 => .toString
  | 2 => .hashCode
  | 3 => .equals
  | _ => .other

def encodeAction : UnsafeAction → UInt8
  | .safe => 0
  | .unsafeCall => 1
  | .needSignature => 2
  | .needCompatibility => 3

-- @describe word
def run (input : Input) : Result :=
  let facts : UnsafeFacts := {
    supplyingNullability := decodeNullability input.supplyingNullability
    hasSignature := input.hasSignature
    hasDeclaredReceiver := input.hasDeclaredReceiver
    compatible := input.compatible
    isMemberExtension := input.isMemberExtension
    hasName := input.hasName
    nameClass := decodeNameClass input.nameClass
    argCount := input.argCount.toNat
  }
  ⟨encodeAction (unsafeActionAtStage (decodeStage input.stage) facts)⟩

end ParserProofs.Runtime.UnsafeNullableImplicitReceiverCall
