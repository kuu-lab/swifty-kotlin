import ParserProofs.FNV1a64

namespace ParserProofs.Runtime.FNV1a64

structure ScanInput where
  words : Array UInt64
  byteCount : UInt64
  state : UInt64

structure ScanResult where
  state : UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.FNV1a64.hashPacked input.state input.byteCount.toNat input.words⟩

end ParserProofs.Runtime.FNV1a64
