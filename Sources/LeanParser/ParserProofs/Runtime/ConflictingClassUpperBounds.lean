import ParserProofs.ConflictingClassUpperBounds

namespace ParserProofs.Runtime.ConflictingClassUpperBounds

open ParserProofs.ConflictingClassUpperBounds

@[extern "kswiftk_lean_class_upper_bound_kind"]
opaque boundKind (context index : USize) : IO UInt8

@[extern "kswiftk_lean_class_upper_bound_is_subtype"]
opaque isSubtype (context left right : USize) : IO Bool

@[extern "kswiftk_lean_emit_conflicting_class_upper_bounds"]
opaque emitConflict (context left right : USize) : IO Unit

private def decodeKind : UInt8 → BoundKind
  | 1 => .primitive
  | 2 => .stringStruct
  | 3 => .classType
  | 4 => .interfaceType
  | _ => .other

@[export kswiftk_lean_conflicting_class_upper_bounds]
def run (context count : USize) : IO Unit := do
  let conflict ← firstConflict count.toNat
    (fun index => return decodeKind (← boundKind context (USize.ofNat index)))
    (fun left right => isSubtype context (USize.ofNat left) (USize.ofNat right))
  if let some (left, right) := conflict then
    emitConflict context (USize.ofNat left) (USize.ofNat right)

end ParserProofs.Runtime.ConflictingClassUpperBounds
