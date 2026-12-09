import ParserProofs.InlineMetadataDependencies

namespace ParserProofs.Runtime.InlineMetadataDependenciesFFI

open ParserProofs.InlineMetadataDependencies (collectM)

@[extern "kswiftk_lean_inline_metadata_root"]
opaque readRoot (context index : USize) : UInt64

@[extern "kswiftk_lean_inline_metadata_load_row"]
opaque loadRow (context : USize) (node : UInt64) : IO USize

@[extern "kswiftk_lean_inline_metadata_read_edge"]
opaque readEdge (context index : USize) : IO UInt64

@[extern "kswiftk_lean_inline_metadata_emit_symbol"]
opaque emitSymbol (context : USize) (symbol : UInt32) : IO Unit

-- Dependency words store the Int32 bit pattern above a low-bit type tag.
@[export kswiftk_lean_inline_metadata_dependencies_compute]
def compute (context rootCount : USize) : IO Unit := do
  let roots := (Array.range rootCount.toNat).map fun index => readRoot context index.toUSize
  let required ← collectM roots fun node => do
    let count ← loadRow context node
    let mut row := Array.emptyWithCapacity count.toNat
    for index in [:count.toNat] do
      row := row.push (← readEdge context index.toUSize)
    return row
  for node in required do
    emitSymbol context (node >>> 1).toUInt32

end ParserProofs.Runtime.InlineMetadataDependenciesFFI
