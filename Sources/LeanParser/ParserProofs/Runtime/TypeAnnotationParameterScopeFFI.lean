import ParserProofs.TypeAnnotationParameterScope
import ParserProofs.GeneratedEnumCodes

namespace ParserProofs.Runtime.TypeAnnotationParameterScopeFFI

open ParserProofs.TypeAnnotationParameterScope

@[extern "kswiftk_lean_type_annotation_scope_query"]
private opaque query (context : USize) (operation : UInt8) (index : UInt64) : IO UInt64

@[extern "kswiftk_lean_type_annotation_scope_emit"]
private opaque emit (context : USize) (name symbol : UInt32) : IO Unit

private def missing : UInt64 := 0xffffffffffffffff

private def readOwner (context : USize) (symbol : UInt32) : IO Owner := do
  let flags ← query context 0 symbol.toUInt64
  let kindCode := (flags &&& 3).toNat
  let kind := if kindCode == ParserProofs.GeneratedEnumCodes.typeAnnotationScopeOwnerNominal then .nominal
    else if kindCode == ParserProofs.GeneratedEnumCodes.typeAnnotationScopeOwnerTypeAlias then .typeAlias
    else .other
  return ⟨kind, flags &&& 4 != 0, flags &&& 8 != 0⟩

private def readParameters (context : USize) (symbol : UInt32) (source : ParameterSource)
    (bindings : Bindings) : IO Bindings := do
  let operation := match source with
    | .nominal => 2
    | .typeAlias => 3
    | .signature => 4
  let count ← query context operation symbol.toUInt64
  let mut result := bindings
  for index in [:count.toNat] do
    let entry ← query context 5 index.toUInt64
    if entry != missing then
      result := bind result (entry >>> 32).toUInt32 entry.toUInt32
  return result

@[export kswiftk_lean_type_annotation_scope_compute]
def compute (context : USize) (first : UInt32) : IO UInt64 := do
  let metadata : Metadata IO := {
    owner := readOwner context
    parent := fun symbol => do
      let parent ← query context 1 symbol.toUInt64
      return if parent == missing then none else some parent.toUInt32
    parameters := readParameters context
  }
  let some bindings ← collect metadata first | return missing
  for (name, symbol) in bindings.toList do
    emit context name symbol
  return 0

end ParserProofs.Runtime.TypeAnnotationParameterScopeFFI
