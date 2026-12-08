import ParserProofs.ConstructorThisReceivers

namespace ParserProofs.Runtime.ConstructorThisReceiverSelection

structure ScanInput where
  compatibility : ByteArray

structure ScanResult where
  offset : UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let selected := ParserProofs.ConstructorThisReceivers.firstCompatible input.compatibility.toList
  ⟨UInt64.ofNat (selected.getD input.compatibility.size)⟩

end ParserProofs.Runtime.ConstructorThisReceiverSelection
