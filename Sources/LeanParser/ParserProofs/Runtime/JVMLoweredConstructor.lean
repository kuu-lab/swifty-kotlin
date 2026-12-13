import ParserProofs.JVMLoweredConstructor

namespace ParserProofs.Runtime.JVMLoweredConstructor

structure JVMLoweredConstructorInput where
  flagsAndDescriptor : ByteArray
  parameterCount : UInt64
  resolvedParameterCount : UInt64

structure JVMLoweredConstructorResult where
  eligible : Bool
  descriptorPrefix : UInt64
  stripMarker : Bool
  defaults : Array UInt64

-- @describe word
def run (input : JVMLoweredConstructorInput) : JVMLoweredConstructorResult :=
  let bytes := input.flagsAndDescriptor
  let flags := bytes.extract 0 input.parameterCount.toNat
  let descriptor := bytes.extract input.parameterCount.toNat bytes.size
  match ParserProofs.JVMLoweredConstructor.plan descriptor flags input.resolvedParameterCount.toNat with
  | some plan => ⟨true, plan.descriptorPrefix.toUInt64, plan.stripMarker, plan.defaults.map UInt8.toUInt64⟩
  | none => ⟨false, 0, false, #[]⟩

end ParserProofs.Runtime.JVMLoweredConstructor
