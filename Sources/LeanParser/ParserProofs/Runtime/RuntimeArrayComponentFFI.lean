import ParserProofs.RuntimeArrayComponent

namespace ParserProofs.Runtime.RuntimeArrayComponentFFI

open ParserProofs.RuntimeArrayComponent

@[extern "kswiftk_lean_array_component_query"]
opaque query (context : USize) (operation : UInt8) (id : UInt32) : IO UInt64

@[extern "kswiftk_lean_array_component_emit"]
opaque emit (context : USize) (reified : Bool) (id : UInt32) : IO Unit

private def decodeOptionalID (word : UInt64) : Option UInt32 :=
  if word >>> 32 == 1 then some word.toUInt32 else none

private def decodeProjection (word : UInt64) : Option Projection :=
  match (word >>> 32).toNat with
  | 1 => some (.invariant word.toUInt32)
  | 2 => some (.out word.toUInt32)
  | 3 => some .in_
  | 4 => some .star
  | _ => none

@[export kswiftk_lean_array_component_project]
def project (word : UInt64) (anyType : UInt32) : UInt64 :=
  match decodeProjection word with
  | none => 0
  | some projection => ((1 : UInt64) <<< 32) ||| (elementType anyType projection).toUInt64

@[export kswiftk_lean_array_component_plan]
def compute (context : USize) (input anyType : UInt32) (useReified : Bool) : IO Unit := do
  let lookup : Lookup IO := {
    normalize := fun id => return (← query context 0 id).toUInt32
    parameter := fun id => return decodeOptionalID (← query context 1 id)
    isReified := fun id => return (← query context 2 id) != 0
    firstBound := fun id => return decodeOptionalID (← query context 3 id)
    projection := fun id => return decodeProjection (← query context 4 id)
  }
  match ← plan lookup anyType useReified input with
  | .unknown => pure ()
  | .descriptors reified classifiers =>
    if let some parameter := reified then
      emit context true parameter
    for type in classifiers do
      emit context false type

end ParserProofs.Runtime.RuntimeArrayComponentFFI
