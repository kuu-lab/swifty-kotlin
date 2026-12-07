import ParserProofs.JVMClassCursor

namespace ParserProofs.Runtime.JVMClassCursorFFI

open ParserProofs.JVMClassCursor

@[extern "kswiftk_lean_jvm_class_cursor_byte"]
opaque readByte (context : USize) (index : USize) : UInt8

@[extern "kswiftk_lean_jvm_class_cursor_position"]
opaque writePosition (context : USize) (position : USize) : IO Unit

@[export kswiftk_lean_jvm_class_cursor_scan]
def scan (context size offset : USize) (width : UInt8) (distance : UInt64) : IO UInt64 := do
  let readWidth (width : Width) :=
    read width size.toNat (fun index => readByte context (USize.ofNat index)) offset.toNat
  let (value, next) ← match width with
    | 0 => pure (skip size.toNat offset.toNat distance.toInt64.toInt)
    | 1 => pure (readWidth .u1)
    | 2 => pure (readWidth .u2)
    | 4 => pure (readWidth .u4)
    | _ => throw (IO.userError "invalid JVM class cursor width")
  writePosition context (USize.ofNat next)
  return match value with
    | some word => UInt64.ofNat word
    | none => 4294967296

end ParserProofs.Runtime.JVMClassCursorFFI
