import ParserProofs.JVMMetadataFlags

namespace ParserProofs.Runtime.JVMMetadataTypeAliasFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  isPrivate : Bool := false
  isProtected : Bool := false
  isInternal : Bool := false
  hasAnnotations : Bool := false

structure Result where
  flags : UInt16

-- @describe scalar
def run (input : Input) : Result :=
  ⟨visibility input.isPrivate input.isProtected input.isInternal |||
    flag input.hasAnnotations 1⟩

example : (run {}).flags = 6 := rfl
example : (run {isPrivate := true, isInternal := true, hasAnnotations := true}).flags = 3 := rfl

end ParserProofs.Runtime.JVMMetadataTypeAliasFlags
