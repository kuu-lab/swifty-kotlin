import ParserProofs.JVMAtomicMethod

namespace ParserProofs.Runtime.JVMAtomicMethod

open ParserProofs.JVMAtomicMethod

structure Input where
  bytes : ByteArray
  ownerSize : UInt64
  ownerIsCalleeParent : Bool
  isUserDeclaration : Bool
  java8 : Bool
  hasLabels : Bool
  hasSpread : Bool
  arity : UInt64

structure Result where
  hasMethod : Bool
  resultCarrier : UInt8
  words : Array UInt64

private def carrierCode : Carrier → UInt8
  | .unit => 0
  | .boolean => 1
  | .int => 2
  | .long => 3
  | .object => 4

-- @describe word
def run (input : Input) : Result := Id.run do
  let split := input.ownerSize.toNat
  let noMethod : Result := ⟨false, 0, #[]⟩
  if split > input.bytes.size then return noMethod
  let some owner := String.fromUTF8? (input.bytes.extract 0 split) | return noMethod
  let some member := String.fromUTF8? (input.bytes.extract split input.bytes.size) | return noMethod
  let some method := plan owner member input.ownerIsCalleeParent input.isUserDeclaration
    input.java8 input.hasLabels input.hasSpread input.arity.toNat | return noMethod
  let carriers := method.parameters.toArray.map fun carrier => (carrierCode carrier).toUInt64
  let name := method.name.toUTF8.data.map UInt8.toUInt64
  return ⟨true, carrierCode method.result, carriers ++ name⟩

end ParserProofs.Runtime.JVMAtomicMethod
