import ParserProofs.NestedCallExpectedType

set_option warningAsError true

namespace ParserProofs.Runtime.NestedCallExpectedTypeFFI

open ParserProofs.NestedCallExpectedType

@[extern "kswiftk_lean_nested_call_expected_shape"]
opaque readShape (context : USize) (type : UInt32) : IO UInt64

@[extern "kswiftk_lean_nested_call_expected_argument"]
opaque readArgument (context : USize) (type : UInt32) (index : USize) : IO UInt64

@[extern "kswiftk_lean_nested_call_expected_is_linked_hash_map"]
opaque isLinkedHashMap (context : USize) : IO Bool

@[extern "kswiftk_lean_nested_call_expected_emit_invariant_argument"]
opaque emitInvariantArgument (context : USize) (type : UInt32) : IO Unit

-- The high word is a shape or projection tag. Nominal shape tags encode arity + 3.
-- The low word carries the nominal symbol or the projected type ID.
private def typeView (context : USize) : TypeView IO where
  shape type := do
    let word ← readShape context type
    return match (word >>> 32).toNat with
      | 0 => .other
      | 1 => .any
      | 2 => .nullableAny
      | arity + 3 => .nominal word.toUInt32 arity
  argument type index := do
    let word ← readArgument context type (USize.ofNat index)
    return match word >>> 32 with
      | 0 => .star
      | 1 => .invariant word.toUInt32
      | 2 => .covariant word.toUInt32
      | _ => .contravariant word.toUInt32

-- Refinement returns 0 or 1. A concrete plan returns 0 for no candidate,
-- 1 for the original nominal type, or 2 for the LinkedHashMap constructor.
@[export kswiftk_lean_nested_call_expected_compute]
def compute (context : USize) (mode : UInt8) (original expected : UInt32) : IO UInt64 := do
  let view := typeView context
  match mode with
  | 0 => return if ← refinesAnyArgument view original expected then 1 else 0
  | 1 =>
    let some plan ← concretePlan view original expected (isLinkedHashMap context) | return 0
    for type in plan.invariantArguments do
      emitInvariantArgument context type
    return match plan.source with
      | .original => 1
      | .linkedHashMap => 2
  | _ => throw (IO.userError "Unknown nested call expected type operation")

end ParserProofs.Runtime.NestedCallExpectedTypeFFI
