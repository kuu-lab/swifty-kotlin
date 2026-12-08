/-
Record-shaped accessor visibility violation check for the generated scalar binding.
-/
import ParserProofs.DeclarationVisibility

namespace ParserProofs.Runtime.AccessorVisibility

open ParserProofs.DeclarationVisibility

structure Input where
  property : UInt8
  getter : UInt8
  setter : UInt8

structure Result where
  violations : UInt8

def decode : UInt8 → Option Visibility
  | 1 => some .publicScope
  | 2 => some .privateScope
  | 3 => some .internalScope
  | 4 => some .protectedScope
  | _ => none

-- @describe scalar
def run (input : Input) : Result :=
  let effective := decode input.property
  ⟨(if getterMismatch effective (decode input.getter) then 1 else 0) |||
    (if setterMismatch effective (decode input.setter) then 2 else 0)⟩

end ParserProofs.Runtime.AccessorVisibility
