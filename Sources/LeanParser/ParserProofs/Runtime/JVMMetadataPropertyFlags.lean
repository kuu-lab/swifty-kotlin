import ParserProofs.JVMMetadataFlags

namespace ParserProofs.Runtime.JVMMetadataPropertyFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  getterAccess : UInt16 := 0
  isPrivate : Bool := false
  isProtected : Bool := false
  isInternal : Bool := false
  isGetterAbstract : Bool := false
  isConst : Bool := false
  hasAnnotationsMethod : Bool := false
  hasSetter : Bool := false
  isLateinit : Bool := false
  hasDelegate : Bool := false
  isMovedFromInterfaceCompanion : Bool := false

structure Result where
  flags : UInt16
  jvmFlags : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let modifierBits := if input.isConst then 2048 ||| 8192
    else modality input.isGetterAbstract (input.getterAccess &&& ClassfileAccess.finalMask == 0)
  ⟨visibility input.isPrivate input.isProtected input.isInternal |||
    modifierBits ||| flag input.hasAnnotationsMethod 1 ||| 512 |||
    flag input.hasSetter (256 ||| 1024) ||| flag input.isLateinit 4096 |||
    flag input.hasDelegate 32768, flag input.isMovedFromInterfaceCompanion 1 |>.toUInt8⟩

example : (run {}).flags = 534 := rfl
example : (run {getterAccess := 0x10, isProtected := true, hasSetter := true}).flags = 1796 := rfl
example : (run {isGetterAbstract := true, isConst := true}).flags = 10758 := rfl
example : (run {isMovedFromInterfaceCompanion := true}).jvmFlags = 1 := rfl

end ParserProofs.Runtime.JVMMetadataPropertyFlags
