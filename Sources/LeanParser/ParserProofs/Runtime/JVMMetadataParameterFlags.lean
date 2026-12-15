import ParserProofs.JVMMetadataFlags

namespace ParserProofs.Runtime.JVMMetadataParameterFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  usesInlineModifier : Bool := false
  hasDefaultValue : Bool := false
  hasAnnotations : Bool := false

structure Result where
  flags : UInt16

-- @describe scalar
def run (input : Input) : Result :=
  ⟨flag input.usesInlineModifier 8 ||| flag input.hasDefaultValue 2 |||
    flag input.hasAnnotations 1⟩

example : (run {}).flags = 0 := rfl
example : (run {usesInlineModifier := true, hasDefaultValue := true, hasAnnotations := true}).flags = 11 := rfl

end ParserProofs.Runtime.JVMMetadataParameterFlags
