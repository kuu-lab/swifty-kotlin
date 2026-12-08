import ParserProofs.JVMMetadataFlags

namespace ParserProofs.Runtime.JVMMetadataParameterFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  usesInlineModifier : UInt8 := 0
  hasDefaultValue : UInt8 := 0
  hasAnnotations : UInt8 := 0

structure Result where
  flags : UInt16

-- @describe scalar
def run (input : Input) : Result :=
  ⟨flag (input.usesInlineModifier != 0) 8 ||| flag (input.hasDefaultValue != 0) 2 |||
    flag (input.hasAnnotations != 0) 1⟩

example : (run {}).flags = 0 := rfl
example : (run {usesInlineModifier := 1, hasDefaultValue := 1, hasAnnotations := 1}).flags = 11 := rfl

end ParserProofs.Runtime.JVMMetadataParameterFlags
