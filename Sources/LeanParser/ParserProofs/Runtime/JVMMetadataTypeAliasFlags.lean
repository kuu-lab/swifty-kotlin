import ParserProofs.JVMMetadataFlags

namespace ParserProofs.Runtime.JVMMetadataTypeAliasFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  isPrivate : UInt8 := 0
  isProtected : UInt8 := 0
  isInternal : UInt8 := 0
  hasAnnotations : UInt8 := 0

structure Result where
  flags : UInt16

-- @describe scalar
def run (input : Input) : Result :=
  ⟨visibility (input.isPrivate != 0) (input.isProtected != 0) (input.isInternal != 0) |||
    flag (input.hasAnnotations != 0) 1⟩

example : (run {}).flags = 6 := rfl
example : (run {isPrivate := 1, isInternal := 1, hasAnnotations := 1}).flags = 3 := rfl

end ParserProofs.Runtime.JVMMetadataTypeAliasFlags
