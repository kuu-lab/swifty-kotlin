import ParserProofs.NestedCallTypeContainment
import Init.Data.SInt.Basic

namespace ParserProofs.Runtime.NestedCallTypeContainmentFFI

open ParserProofs.NestedCallTypeContainment

@[extern "kswiftk_lean_nested_call_type_read_node"]
opaque readNodeWord (context : USize) (type : UInt32) : UInt64

@[extern "kswiftk_lean_nested_call_type_read_child"]
opaque readChildWord (context : USize) (type : UInt32) (index : USize) : UInt64

private def decodeTag : UInt8 → TypeTag
  | 1 => .nothing
  | 2 => .error
  | _ => .other

@[export kswiftk_lean_nested_call_type_contains_compute]
def compute (context : USize) (root : UInt32) (target : UInt8) (depth : UInt64) : UInt8 :=
  let found := Id.run <| contains
    (fun type => do
      let word := readNodeWord context type
      pure { tag := decodeTag (word.toUInt8 &&& 3), childCount := (word >>> 2).toNat })
    (fun type index => do
      let word := readChildWord context type (USize.ofNat index)
      pure (if word == 0xffffffffffffffff then none else some word.toUInt32))
    (decodeTag target) (budget depth.toInt64.toInt) root
  if found then 1 else 0

end ParserProofs.Runtime.NestedCallTypeContainmentFFI
