/-
Record-shaped integer literal decode for the generated scan binding.
-/
import ParserProofs.IntegerLiteral

open ParserProofs.IntegerLiteral

namespace ParserProofs.Runtime.IntegerLiteral

structure ScanInput where
  bytes : ByteArray
  kind : UInt8

structure ScanResult where
  outcome : UInt8
  bits : UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let spelling := input.bytes.toList
  if input.kind == 4 then
    ⟨if isIntMinMagnitude spelling then 6 else 7, 0⟩
  else match input.kind with
  | 0 | 1 | 2 | 3 =>
    let literalKind : Kind := match input.kind with
      | 0 => .int
      | 1 => .long
      | 2 => .uint
      | _ => .ulong
    match decode literalKind spelling with
    | .int value => ⟨0, value.toInt64.toUInt64⟩
    | .long value => ⟨1, value.toInt64.toUInt64⟩
    | .uint value => ⟨2, UInt64.ofNat value⟩
    | .ulong value => ⟨3, UInt64.ofNat value⟩
    | .invalidMagnitude => ⟨4, 0⟩
    | .signedOverflow => ⟨5, 0⟩
  | _ => ⟨4, 0⟩

end ParserProofs.Runtime.IntegerLiteral
