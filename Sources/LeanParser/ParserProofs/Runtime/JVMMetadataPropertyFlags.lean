import ParserProofs.JVMMetadataFlags

namespace ParserProofs.Runtime.JVMMetadataPropertyFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  getterAccess : UInt16 := 0
  isPrivate : UInt8 := 0
  isProtected : UInt8 := 0
  isInternal : UInt8 := 0
  isGetterAbstract : UInt8 := 0
  isConst : UInt8 := 0
  hasAnnotationsMethod : UInt8 := 0
  hasSetter : UInt8 := 0
  isLateinit : UInt8 := 0
  hasDelegate : UInt8 := 0
  isMovedFromInterfaceCompanion : UInt8 := 0

structure Result where
  flags : UInt16
  jvmFlags : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let modifierBits := if input.isConst != 0 then 2048 ||| 8192
    else modality (input.isGetterAbstract != 0) (input.getterAccess &&& ClassfileAccess.finalMask == 0)
  ⟨visibility (input.isPrivate != 0) (input.isProtected != 0) (input.isInternal != 0) |||
    modifierBits ||| flag (input.hasAnnotationsMethod != 0) 1 ||| 512 |||
    flag (input.hasSetter != 0) (256 ||| 1024) ||| flag (input.isLateinit != 0) 4096 |||
    flag (input.hasDelegate != 0) 32768, flag (input.isMovedFromInterfaceCompanion != 0) 1 |>.toUInt8⟩

example : (run {}).flags = 534 := rfl
example : (run {getterAccess := 0x10, isProtected := 1, hasSetter := 1}).flags = 1796 := rfl
example : (run {isGetterAbstract := 1, isConst := 1}).flags = 10758 := rfl
example : (run {isMovedFromInterfaceCompanion := 1}).jvmFlags = 1 := rfl

end ParserProofs.Runtime.JVMMetadataPropertyFlags
