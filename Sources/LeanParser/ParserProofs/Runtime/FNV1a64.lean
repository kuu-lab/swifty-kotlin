import ParserProofs.FNV1a64

namespace ParserProofs.Runtime.FNV1a64

structure ScanInput where
  bytes : ByteArray
  state : UInt64

structure ScanResult where
  state : UInt64

def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.FNV1a64.fnv1a64 input.state input.bytes.data⟩

end ParserProofs.Runtime.FNV1a64
