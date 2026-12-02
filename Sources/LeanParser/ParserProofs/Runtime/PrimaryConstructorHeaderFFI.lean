import ParserProofs.PrimaryConstructorHeader
import ParserProofs.Runtime.TypeArgumentScans

namespace ParserProofs.Runtime.PrimaryConstructorHeaderFFI

open TypeArguments.FFI

@[extern "kswiftk_lean_emit_primary_constructor_header_item"]
opaque emitItem (context : USize) (isAnnotation : UInt8)
    (start nameStart nameEnd argumentsStart endIndex : USize) : IO Unit

@[export kswiftk_lean_primary_constructor_header]
def scanFrom (context count start : USize) : IO UInt64 := do
  let scan := PrimaryConstructorHeader.scan (callbackInput context count) start.toNat
  for index in scan.modifiers do
    emitItem context 0 index.toUSize 0 0 0 0
  for range in scan.annotations do
    emitItem context 1 range.start.toUSize range.nameStart.toUSize range.nameEnd.toUSize
      range.argumentsStart.toUSize range.endIndex.toUSize
  return scan.stopIndex.toUInt64

end ParserProofs.Runtime.PrimaryConstructorHeaderFFI
