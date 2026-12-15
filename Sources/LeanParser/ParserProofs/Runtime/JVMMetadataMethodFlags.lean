import ParserProofs.JVMMetadataFlags

namespace ParserProofs.Runtime.JVMMetadataMethodFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  access : UInt16 := 0
  hasAccess : Bool := false
  isPrivate : Bool := false
  isInternal : Bool := false
  isAbstract : Bool := false
  hasAnnotations : Bool := false
  isOperator : Bool := false
  isInfix : Bool := false
  isInline : Bool := false
  isSuspend : Bool := false
  isConstructor : Bool := false
  isSecondary : Bool := false
  isCustomAccessor : Bool := false
  isInlineAccessor : Bool := false

structure Result where
  flags : UInt16

-- @describe scalar
def run (input : Input) : Result :=
  let access := if input.hasAccess then input.access else 0
  let common := flag input.hasAnnotations 1 |||
    methodVisibility input.isPrivate input.isInternal access
  if input.isConstructor then
    ⟨common ||| flag input.isSecondary 16⟩
  else
    ⟨common ||| modality input.isAbstract (input.hasAccess && access &&& ClassfileAccess.finalMask == 0) |||
      flag input.isOperator 256 ||| flag input.isInfix 512 |||
      flag input.isInline 1024 ||| flag input.isSuspend 8192 |||
      flag input.isCustomAccessor 64 ||| flag input.isInlineAccessor 256⟩

example : (run {}).flags = 6 := rfl
example : (run {hasAccess := true}).flags = 22 := rfl
example : (run {hasAccess := true, access := 0x14, isAbstract := true}).flags = 36 := rfl
example : (run { hasAccess := true, access := 0x14, isInternal := true,
                 isInlineAccessor := true, isCustomAccessor := true }).flags = 320 := rfl
example : (run { hasAccess := true, access := 0x4, isAbstract := true, isOperator := true,
                 isConstructor := true, isSecondary := true, hasAnnotations := true }).flags = 21 := rfl

end ParserProofs.Runtime.JVMMetadataMethodFlags
