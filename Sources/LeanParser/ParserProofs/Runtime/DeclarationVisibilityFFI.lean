import ParserProofs.DeclarationVisibility

set_option warningAsError true

namespace ParserProofs.Runtime.DeclarationVisibilityFFI

open ParserProofs.DeclarationVisibility

-- Zero denotes an absent visibility. Positive values follow Swift Visibility.rawValue + 1.
def encode : Visibility → UInt8
  | .publicScope => 1
  | .privateScope => 2
  | .internalScope => 3
  | .protectedScope => 4

def decode : UInt8 → Option Visibility
  | 1 => some .publicScope
  | 2 => some .privateScope
  | 3 => some .internalScope
  | 4 => some .protectedScope
  | _ => none

def decodeModifiers (mask : UInt8) : Modifiers :=
  { hasPublic := mask &&& 1 != 0
    hasPrivate := mask &&& 4 != 0
    hasInternal := mask &&& 2 != 0
    hasProtected := mask &&& 8 != 0 }

def packConflicts : List (Visibility × Visibility) → UInt64
  | [] => 0
  | (name, partner) :: rest =>
    (encode name).toUInt64 ||| ((encode partner).toUInt64 <<< 4) ||| (packConflicts rest <<< 8)

@[export kswiftk_lean_declaration_visibility]
def modifierPlan (mask : UInt8) : UInt64 :=
  let modifiers := decodeModifiers mask
  -- The low byte holds the effective visibility, followed by one byte per diagnostic.
  (encode (declaredVisibility modifiers)).toUInt64 ||| (packConflicts (conflicts modifiers) <<< 8)

@[export kswiftk_lean_accessor_visibility]
def accessorViolations (property getter setter : UInt8) : UInt8 :=
  let effective := decode property
  (if getterMismatch effective (decode getter) then 1 else 0) |||
    (if setterMismatch effective (decode setter) then 2 else 0)

end ParserProofs.Runtime.DeclarationVisibilityFFI
