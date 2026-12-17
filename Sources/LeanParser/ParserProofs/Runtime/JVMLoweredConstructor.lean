import ParserProofs.JVMLoweredConstructor

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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

-- @describe word ParserProofs.Runtime.JVMLoweredConstructor.run
def run (input : JVMLoweredConstructorInput) : JVMLoweredConstructorResult :=
  let bytes := input.flagsAndDescriptor
  let flags := bytes.extract 0 input.parameterCount.toNat
  let descriptor := bytes.extract input.parameterCount.toNat bytes.size
  match ParserProofs.JVMLoweredConstructor.plan descriptor flags input.resolvedParameterCount.toNat with
  | some plan => ⟨true, plan.descriptorPrefix.toUInt64, plan.stripMarker, plan.defaults.map UInt8.toUInt64⟩
  | none => ⟨false, 0, false, #[]⟩

end ParserProofs.Runtime.JVMLoweredConstructor
end

section
namespace ParserProofs.Runtime.JVMLoweredConstructorVisibility

structure VisibilityInput where
  flags : UInt32

structure VisibilityResult where
  isProtected : Option Bool

-- @describe scalar ParserProofs.Runtime.JVMLoweredConstructorVisibility.run
def run (input : VisibilityInput) : VisibilityResult :=
  ⟨JVMLoweredConstructor.visibility input.flags⟩

end ParserProofs.Runtime.JVMLoweredConstructorVisibility
end
