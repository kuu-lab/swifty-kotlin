import ParserProofs.ProtoVarint

namespace ParserProofs.Runtime.KlibUVarint

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  outcome : UInt8
  consumed : UInt64
  value : UInt32

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes
  match ProtoVarint.decodeUInt32 ⟨bytes.size, fun index => (bytes.get! index).toNat⟩ with
  | .success value next => ⟨0, UInt64.ofNat next, UInt32.ofNat value⟩
  | .truncated next => ⟨1, UInt64.ofNat next, 0⟩
  | .overflow next => ⟨2, UInt64.ofNat next, 0⟩

end ParserProofs.Runtime.KlibUVarint
