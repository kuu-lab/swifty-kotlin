import ParserProofs.CompactIndexScalarCodec

namespace ParserProofs.Runtime.CompactIndexScalarEncode

structure Input where
  bits : UInt64

-- @describe word
def run (input : Input) : CompactIndexScalarCodec.Bytes :=
  CompactIndexScalarCodec.encode input.bits

end ParserProofs.Runtime.CompactIndexScalarEncode
