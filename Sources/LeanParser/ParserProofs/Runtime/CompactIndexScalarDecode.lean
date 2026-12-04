import ParserProofs.CompactIndexScalarCodec

namespace ParserProofs.Runtime.CompactIndexScalarDecode

structure Result where
  bits : UInt64

def run (input : CompactIndexScalarCodec.Bytes) : Result :=
  ⟨CompactIndexScalarCodec.decode input⟩

end ParserProofs.Runtime.CompactIndexScalarDecode
