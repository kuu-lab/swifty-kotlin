import ParserProofs.JsExportableToFile

namespace ParserProofs.Runtime.JsExportableType

open ParserProofs.JsExportableType

structure ScanInput where
  bytes : ByteArray
  nodeCount : UInt64
  edgeCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let legal := isExportable input.bytes.toList input.nodeCount.toNat input.edgeCount.toNat
  ⟨#[if legal then 1 else 0]⟩

end ParserProofs.Runtime.JsExportableType
