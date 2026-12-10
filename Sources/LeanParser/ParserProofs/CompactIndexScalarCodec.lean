namespace ParserProofs.CompactIndexScalarCodec

structure Bytes where
  b0 : UInt8
  b1 : UInt8
  b2 : UInt8
  b3 : UInt8
  b4 : UInt8
  b5 : UInt8
  b6 : UInt8
  b7 : UInt8

def encode (bits : UInt64) : Bytes :=
  ⟨bits.toUInt8, (bits >>> 8).toUInt8, (bits >>> 16).toUInt8, (bits >>> 24).toUInt8,
    (bits >>> 32).toUInt8, (bits >>> 40).toUInt8, (bits >>> 48).toUInt8, (bits >>> 56).toUInt8⟩

def decode (bytes : Bytes) : UInt64 :=
  bytes.b0.toUInt64 ||| (bytes.b1.toUInt64 <<< 8) ||| (bytes.b2.toUInt64 <<< 16) |||
    (bytes.b3.toUInt64 <<< 24) ||| (bytes.b4.toUInt64 <<< 32) ||| (bytes.b5.toUInt64 <<< 40) |||
    (bytes.b6.toUInt64 <<< 48) ||| (bytes.b7.toUInt64 <<< 56)

end ParserProofs.CompactIndexScalarCodec
