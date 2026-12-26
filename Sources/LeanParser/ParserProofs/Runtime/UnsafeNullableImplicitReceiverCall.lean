import ParserProofs.TypeAliasNullReified

namespace ParserProofs.Runtime.UnsafeNullableImplicitReceiverCall

open ParserProofs.ImplicitReceiverNullability

structure Input where
  stage : UnsafeStage
  supplyingNullability : ParserProofs.Nullability
  hasSignature : Bool
  hasDeclaredReceiver : Bool
  compatible : Bool
  isMemberExtension : Bool
  hasName : Bool
  nameClass : NameClass
  argCount : UInt64

structure Result where
  action : UnsafeAction

-- @describe scalar
def run (input : Input) : Result :=
  let facts : UnsafeFacts := {
    supplyingNullability := input.supplyingNullability
    hasSignature := input.hasSignature
    hasDeclaredReceiver := input.hasDeclaredReceiver
    compatible := input.compatible
    isMemberExtension := input.isMemberExtension
    hasName := input.hasName
    nameClass := input.nameClass
    argCount := input.argCount.toNat
  }
  ⟨unsafeActionAtStage input.stage facts⟩

end ParserProofs.Runtime.UnsafeNullableImplicitReceiverCall
