import ParserProofs.JVMMetadataFlags

namespace ParserProofs.Runtime.JVMMetadataClassFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  access : UInt16 := 0
  isPrivate : Bool := false
  isProtected : Bool := false
  isInternal : Bool := false
  isSealed : Bool := false
  isInterface : Bool := false
  hasAnnotations : Bool := false
  isValue : Bool := false
  isFunInterface : Bool := false
  isData : Bool := false
  isInner : Bool := false
  isCompanion : Bool := false
  isObject : Bool := false
  isEnum : Bool := false
  isAnnotation : Bool := false

structure Result where
  flags : UInt16
  jvmFlags : UInt8

def kind (input : Input) : UInt16 :=
  if input.isCompanion then 384
  else if input.isObject then 320
  else if input.isEnum then 128
  else if input.isAnnotation then 256
  else if input.isInterface then 64
  else 0

-- @describe scalar
def run (input : Input) : Result :=
  let classModality := if input.isSealed then 48
    else modality (input.isInterface || input.access &&& ClassfileAccess.abstractMask != 0)
      (input.access &&& ClassfileAccess.finalMask == 0)
  ⟨visibility input.isPrivate input.isProtected input.isInternal |||
    classModality ||| kind input ||| flag input.hasAnnotations 1 |||
    flag input.isValue 8192 ||| flag input.isFunInterface 16384 |||
    flag input.isData 1024 ||| flag input.isInner 512,
    flag input.isInterface 1 |>.toUInt8⟩

example : (run {isSealed := true, isInterface := true, access := 0x0400}).flags = 118 := rfl
example : (run {isAnnotation := true, isInterface := true}).flags = 294 := rfl
example : (run {isCompanion := true, isObject := true, access := 0x10}).flags = 390 := rfl
example : (run {isInterface := true}).jvmFlags = 1 := rfl

end ParserProofs.Runtime.JVMMetadataClassFlags
