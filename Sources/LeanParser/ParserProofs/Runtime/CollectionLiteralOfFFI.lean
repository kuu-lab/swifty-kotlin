import ParserProofs.CollectionLiteralOf

set_option warningAsError true

namespace ParserProofs.Runtime.CollectionLiteralOfFFI

open ParserProofs.CollectionLiteralOf

@[export kswiftk_lean_collection_literal_of_invalid_site]
def invalidSite (isCompanionMember : UInt8) : UInt8 :=
  if invalidDeclarationSite (isCompanionMember != 0) then 1 else 0

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

@[export kswiftk_lean_collection_literal_of_targets]
def targets (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let members : List Member := (List.range inputCount.toNat).map fun index =>
    let flags := readInput context (UInt64.ofNat index)
    ⟨flags &&& 1 != 0, flags &&& 2 != 0, flags &&& 4 != 0⟩
  let indices := diagnosticTargets members
  for (target, offset) in indices.zipIdx do
    writeOutput context (UInt64.ofNat offset) (UInt64.ofNat target)
  return UInt64.ofNat indices.length

end ParserProofs.Runtime.CollectionLiteralOfFFI
