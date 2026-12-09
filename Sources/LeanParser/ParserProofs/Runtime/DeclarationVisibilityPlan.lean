/-
Record-shaped declaration visibility modifier plan for the generated scalar binding.
-/
import ParserProofs.DeclarationVisibility

namespace ParserProofs.Runtime.DeclarationVisibilityPlan

open ParserProofs.DeclarationVisibility

structure Input where
  mask : UInt8

structure Result where
  packed : UInt64

def encode : Visibility → UInt8
  | .publicScope => 1
  | .privateScope => 2
  | .internalScope => 3
  | .protectedScope => 4

def decodeModifiers (mask : UInt8) : Modifiers :=
  { hasPublic := mask &&& 1 != 0
    hasPrivate := mask &&& 4 != 0
    hasInternal := mask &&& 2 != 0
    hasProtected := mask &&& 8 != 0 }

def packConflicts : List (Visibility × Visibility) → UInt64
  | [] => 0
  | (name, partner) :: rest =>
    (encode name).toUInt64 ||| ((encode partner).toUInt64 <<< 4) ||| (packConflicts rest <<< 8)

-- @describe word
def run (input : Input) : Result :=
  let modifiers := decodeModifiers input.mask
  ⟨(encode (declaredVisibility modifiers)).toUInt64 ||| (packConflicts (conflicts modifiers) <<< 8)⟩

end ParserProofs.Runtime.DeclarationVisibilityPlan
