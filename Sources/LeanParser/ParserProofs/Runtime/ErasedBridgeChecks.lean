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
  let result := step (input.mode == 0) nodes [] input.startRaw.toNat (nodes.length + 1)
  let accepts : UInt64 := if result.acceptsNull then 1 else 0
  let hasType : UInt64 := if result.hasCheckType then 1 else 0
  ⟨#[accepts, hasType, UInt64.ofNat result.checkTypeRaw]⟩

end ParserProofs.Runtime.ErasedBridgeChecks
