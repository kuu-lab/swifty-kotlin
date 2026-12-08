import ParserProofs.ErasedBridgeChecks

namespace ParserProofs.Runtime.ErasedBridgeChecks

open ParserProofs.ErasedBridgeChecks

structure ScanInput where
  bytes : ByteArray
  nodeCount : UInt64
  startRaw : UInt64
  mode : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let nodes := parseNodes input.bytes.toList input.nodeCount.toNat
  match checkBound nodes input.startRaw.toNat (input.mode == 0) with
  | none => ⟨#[1, 0, 0]⟩
  | some raw => ⟨#[0, 1, UInt64.ofNat raw]⟩

end ParserProofs.Runtime.ErasedBridgeChecks
