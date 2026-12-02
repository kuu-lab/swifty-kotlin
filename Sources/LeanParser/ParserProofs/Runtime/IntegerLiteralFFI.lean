import ParserProofs.IntegerLiteral

set_option warningAsError true

namespace ParserProofs.Runtime.IntegerLiteralFFI

open ParserProofs.IntegerLiteral

@[extern "kswiftk_lean_integer_literal_write_bits"]
opaque writeBits (context : USize) (bits : UInt64) : IO Unit

@[export kswiftk_lean_integer_literal_compute]
def compute (context : USize) (kind : UInt8) (bytes : ByteArray) : IO UInt64 := do
  let spelling := bytes.toList
  if kind == 4 then
    return if isIntMinMagnitude spelling then 6 else 7
  let literalKind : Kind ← match kind with
    | 0 => pure .int
    | 1 => pure .long
    | 2 => pure .uint
    | 3 => pure .ulong
    | _ => throw (IO.userError "Unknown integer literal kind")
  match decode literalKind spelling with
  | .int value => writeBits context value.toInt64.toUInt64; return 0
  | .long value => writeBits context value.toInt64.toUInt64; return 1
  | .uint value => writeBits context (UInt64.ofNat value); return 2
  | .ulong value => writeBits context (UInt64.ofNat value); return 3
  | .invalidMagnitude => return 4
  | .signedOverflow => return 5

end ParserProofs.Runtime.IntegerLiteralFFI
