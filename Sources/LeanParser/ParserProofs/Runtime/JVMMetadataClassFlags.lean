import ParserProofs.JVMMetadataFlags

namespace ParserProofs.Runtime.JVMMetadataClassFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  access : UInt16 := 0
  isPrivate : UInt8 := 0
  isProtected : UInt8 := 0
  isInternal : UInt8 := 0
  isSealed : UInt8 := 0
  isInterface : UInt8 := 0
  hasAnnotations : UInt8 := 0
  isValue : UInt8 := 0
  isFunInterface : UInt8 := 0
  isData : UInt8 := 0
  isInner : UInt8 := 0
  isCompanion : UInt8 := 0
  isObject : UInt8 := 0
  isEnum : UInt8 := 0
  isAnnotation : UInt8 := 0

structure Result where
  flags : UInt16
  jvmFlags : UInt8

def kind (input : Input) : UInt16 :=
  if input.isCompanion != 0 then 384
  else if input.isObject != 0 then 320
  else if input.isEnum != 0 then 128
  else if input.isAnnotation != 0 then 256
  else if input.isInterface != 0 then 64
  else 0

-- @describe scalar
def run (input : Input) : Result :=
  let classModality := if input.isSealed != 0 then 48
    else modality (input.isInterface != 0 || input.access &&& ClassfileAccess.abstractMask != 0)
      (input.access &&& ClassfileAccess.finalMask == 0)
  ⟨visibility (input.isPrivate != 0) (input.isProtected != 0) (input.isInternal != 0) |||
    classModality ||| kind input ||| flag (input.hasAnnotations != 0) 1 |||
    flag (input.isValue != 0) 8192 ||| flag (input.isFunInterface != 0) 16384 |||
    flag (input.isData != 0) 1024 ||| flag (input.isInner != 0) 512,
    flag (input.isInterface != 0) 1 |>.toUInt8⟩

example : (run {isSealed := 1, isInterface := 1, access := 0x0400}).flags = 118 := rfl
example : (run {isAnnotation := 1, isInterface := 1}).flags = 294 := rfl
example : (run {isCompanion := 1, isObject := 1, access := 0x10}).flags = 390 := rfl
example : (run {isInterface := 1}).jvmFlags = 1 := rfl

end ParserProofs.Runtime.JVMMetadataClassFlags
