/-
Record-shaped protobuf varint decode for the generated scan binding.
-/
import ParserProofs.ProtoVarint

namespace ParserProofs.Runtime.ProtoVarint

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  outcome : UInt8
  consumed : UInt64
  value : UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes
  let result := ProtoVarint.decode ⟨bytes.size, fun index => (bytes.get! index).toNat⟩
  match result with
  | .success value next => ⟨0, UInt64.ofNat next, UInt64.ofNat value⟩
  | .truncated next => ⟨1, UInt64.ofNat next, 0⟩
  | .overflow next => ⟨2, UInt64.ofNat next, 0⟩

end ParserProofs.Runtime.ProtoVarint
