import ParserProofs.JVMMetadataFlags

namespace ParserProofs.Runtime.JVMMetadataMethodFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  access : UInt16 := 0
  hasAccess : UInt8 := 0
  isPrivate : UInt8 := 0
  isInternal : UInt8 := 0
  isAbstract : UInt8 := 0
  hasAnnotations : UInt8 := 0
  isOperator : UInt8 := 0
  isInfix : UInt8 := 0
  isInline : UInt8 := 0
  isSuspend : UInt8 := 0
  isConstructor : UInt8 := 0
  isSecondary : UInt8 := 0
  isCustomAccessor : UInt8 := 0
  isInlineAccessor : UInt8 := 0

structure Result where
  flags : UInt16

-- @describe scalar
def run (input : Input) : Result :=
  let access := if input.hasAccess != 0 then input.access else 0
  let common := flag (input.hasAnnotations != 0) 1 |||
    methodVisibility (input.isPrivate != 0) (input.isInternal != 0) access
  if input.isConstructor != 0 then
    ⟨common ||| flag (input.isSecondary != 0) 16⟩
  else
    ⟨common ||| modality (input.isAbstract != 0) (input.hasAccess != 0 && access &&& ClassfileAccess.finalMask == 0) |||
      flag (input.isOperator != 0) 256 ||| flag (input.isInfix != 0) 512 |||
      flag (input.isInline != 0) 1024 ||| flag (input.isSuspend != 0) 8192 |||
      flag (input.isCustomAccessor != 0) 64 ||| flag (input.isInlineAccessor != 0) 256⟩

example : (run {}).flags = 6 := rfl
example : (run {hasAccess := 1}).flags = 22 := rfl
example : (run {hasAccess := 1, access := 0x14, isAbstract := 1}).flags = 36 := rfl
example : (run { hasAccess := 1, access := 0x14, isInternal := 1,
                 isInlineAccessor := 1, isCustomAccessor := 1 }).flags = 320 := rfl
example : (run { hasAccess := 1, access := 0x4, isAbstract := 1, isOperator := 1,
                 isConstructor := 1, isSecondary := 1, hasAnnotations := 1 }).flags = 21 := rfl

end ParserProofs.Runtime.JVMMetadataMethodFlags
