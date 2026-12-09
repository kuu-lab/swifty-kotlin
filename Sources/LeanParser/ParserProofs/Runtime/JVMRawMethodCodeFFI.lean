import ParserProofs.JVMRawMethodCode

namespace ParserProofs.Runtime.JVMRawMethodCodeFFI

open ParserProofs.JVMRawMethodCode

@[extern "kswiftk_lean_jvm_raw_read_byte"]
opaque readByte (context : USize) (index : USize) : UInt8

@[extern "kswiftk_lean_jvm_raw_matches_name"]
opaque matchesName (context : USize) (name : UInt16) : Bool

@[extern "kswiftk_lean_jvm_raw_write_word"]
opaque writeWord (context : USize) (index value : USize) : IO Unit

@[extern "kswiftk_lean_jvm_raw_emit_row"]
opaque emitRow (context : USize) (a b c d : USize) : IO Unit

private def byteView (context limit : USize) : Bytes :=
  ⟨limit.toNat, fun index => readByte context index.toUSize⟩

private def writeWords (context : USize) (words : List Nat) : IO Unit := do
  for (word, index) in words.zipIdx do
    writeWord context index.toUSize word.toUSize

private def rangeWords : Option ByteRange → List Nat
  | none => [0, 0]
  | some range => [range.start, range.stop]

@[export kswiftk_lean_jvm_raw_method_scan]
def methodScan (context start limit : USize) : IO UInt64 := do
  let some result := scanMethod (byteView context limit) start.toNat
    (matchesName context ·.toUInt16) | return 0
  writeWords context ([result.access, result.name, result.descriptor, result.stop] ++
    rangeWords result.code)
  for attr in result.latestFirst.reverse do
    emitRow context attr.name.toUSize attr.payload.start.toUSize attr.payload.stop.toUSize 0
  return 1

@[export kswiftk_lean_jvm_raw_code_scan]
def codeScan (context start limit : USize) : IO UInt64 := do
  let bytes := byteView context limit
  let some result := scanCode bytes start.toNat (matchesName context ·.toUInt16) | return 0
  let header := result.header
  writeWords context ([header.maxStack, header.maxLocals, header.code.start, header.code.stop] ++
    rangeWords result.stackMap)
  for index in [0:header.exceptionCount] do
    let row := exceptionAt bytes header index
    emitRow context row.startPC.toUSize row.endPC.toUSize row.handlerPC.toUSize row.catchType.toUSize
  return 1

end ParserProofs.Runtime.JVMRawMethodCodeFFI
