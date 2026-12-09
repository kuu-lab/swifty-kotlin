import ParserProofs.InheritedPropertyVisibility
import ParserProofs.Runtime.DeclarationVisibilityPlan

namespace ParserProofs.Runtime.InheritedPropertyVisibilityFFI

open DeclarationVisibility InheritedPropertyVisibility

@[extern "kswiftk_lean_inherited_property_read_fact"]
opaque readFact (context : USize) (node : UInt32) (field : UInt8) : IO UInt64

@[extern "kswiftk_lean_inherited_property_read_ids"]
opaque readIDs (context : USize) (node : UInt32) (children : Bool) : IO (Array UInt32)

private def absent : UInt64 := 18446744073709551615

private def readMember (context : USize) (node : UInt32) : IO Member := do
  let packed ← readFact context node 0
  let name := (packed >>> 32).toUInt32
  -- A zero tag is missing, one is a non-property, and the remaining tags encode visibility.
  return match packed.toUInt8 with
  | 0 => .missing
  | 2 => .property ⟨name, .publicScope⟩
  | 3 => .property ⟨name, .privateScope⟩
  | 4 => .property ⟨name, .internalScope⟩
  | 5 => .property ⟨name, .protectedScope⟩
  | _ => .other

private def readSourceProperty (context : USize) (node : UInt32) : IO (Option SourceProperty) := do
  let packed ← readFact context node 2
  if packed == absent then return none
  let flags := packed.toUInt32
  return some {
    name := (packed >>> 32).toUInt32
    modifiers := DeclarationVisibilityPlan.decodeModifiers flags.toUInt8
    isOverride := (flags &&& 0x04000000) != 0
  }

@[export kswiftk_lean_inherited_property_compute]
def compute (context : USize) (property : UInt32) : IO UInt64 := do
  let graph : Graph IO := {
    parents := fun node => Array.toList <$> readIDs context node false
    children := fun node => Array.toList <$> readIDs context node true
    member := readMember context
    owner := fun node => do
      let owner ← readFact context node 1
      return if owner == absent then none else some owner.toUInt32
    sourceProperty := readSourceProperty context
  }
  let answer ← inheritedVisibility graph property
  return (answer.map DeclarationVisibilityPlan.encode |>.getD 0).toUInt64

end ParserProofs.Runtime.InheritedPropertyVisibilityFFI
