namespace ParserProofs.JVMMetadataFlags

namespace ClassfileAccess

def protectedMask : UInt16 := 0x0004
def finalMask : UInt16 := 0x0010
def abstractMask : UInt16 := 0x0400

end ClassfileAccess

def flag (enabled : Bool) (mask : UInt16) : UInt16 :=
  if enabled then mask else 0

def visibility (isPrivate isProtected isInternal : Bool) : UInt16 :=
  if isPrivate then 2 else if isProtected then 4 else if isInternal then 0 else 6

def methodVisibility (isPrivate isInternal : Bool) (access : UInt16) : UInt16 :=
  visibility isPrivate (!isInternal && access &&& ClassfileAccess.protectedMask != 0) isInternal

def modality (isAbstract isOpen : Bool) : UInt16 :=
  if isAbstract then 32 else flag isOpen 16

example (isProtected isInternal : Bool) : visibility true isProtected isInternal = 2 := rfl
example : visibility false true true = 4 := rfl
example : methodVisibility false true ClassfileAccess.protectedMask = 0 := rfl
example : methodVisibility false false ClassfileAccess.protectedMask = 4 := rfl
example : methodVisibility false false 0x0002 = 6 := rfl

end ParserProofs.JVMMetadataFlags
