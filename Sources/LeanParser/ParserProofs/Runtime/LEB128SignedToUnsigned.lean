import ParserProofs.BinaryWireEncoding

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
/-
Record-shaped signed LEB128 encoding for the generated word binding.
-/

namespace ParserProofs.Runtime.LEB128Signed

structure Input where
  bits : UInt64

structure Result where
  b0 : UInt64
  b1 : UInt64
  b2 : UInt64
  b3 : UInt64
  b4 : UInt64
  b5 : UInt64
  b6 : UInt64
  b7 : UInt64
  b8 : UInt64
  b9 : UInt64
  count : UInt64

private def byteAt (bytes : List Nat) (index : Nat) : UInt64 :=
  UInt64.ofNat (bytes.getD index 0)

-- @describe word ParserProofs.Runtime.LEB128Signed.run
def run (input : Input) : Result :=
  let bytes := ParserProofs.LEB128.encodeSigned input.bits.toInt64.toInt
  ⟨byteAt bytes 0, byteAt bytes 1, byteAt bytes 2, byteAt bytes 3, byteAt bytes 4,
   byteAt bytes 5, byteAt bytes 6, byteAt bytes 7, byteAt bytes 8, byteAt bytes 9,
   UInt64.ofNat bytes.length⟩

end ParserProofs.Runtime.LEB128Signed
end

section
/-
Record-shaped unsigned LEB128 encoding for the generated word binding.
-/

namespace ParserProofs.Runtime.LEB128Unsigned

structure Input where
  value : UInt64

structure Result where
  b0 : UInt64
  b1 : UInt64
  b2 : UInt64
  b3 : UInt64
  b4 : UInt64
  b5 : UInt64
  b6 : UInt64
  b7 : UInt64
  b8 : UInt64
  b9 : UInt64
  count : UInt64

private def byteAt (bytes : List Nat) (index : Nat) : UInt64 :=
  UInt64.ofNat (bytes.getD index 0)

-- @describe word ParserProofs.Runtime.LEB128Unsigned.run
def run (input : Input) : Result :=
  let bytes := ParserProofs.LEB128.encodeUnsigned input.value.toNat
  ⟨byteAt bytes 0, byteAt bytes 1, byteAt bytes 2, byteAt bytes 3, byteAt bytes 4,
   byteAt bytes 5, byteAt bytes 6, byteAt bytes 7, byteAt bytes 8, byteAt bytes 9,
   UInt64.ofNat bytes.length⟩

end ParserProofs.Runtime.LEB128Unsigned
end
