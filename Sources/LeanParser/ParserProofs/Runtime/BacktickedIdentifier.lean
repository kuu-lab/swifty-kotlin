/-
Record-shaped backticked identifier scan for the generated word binding.
-/
import ParserProofs.BacktickedIdentifier

namespace ParserProofs.Runtime.BacktickedIdentifier

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  endOffset : UInt64
  needsDiagnostic : UInt8

def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes
  let result := BacktickedIdentifier.scan (fun index => bytes.get! index) 0 bytes.size
  ⟨UInt64.ofNat result.endOffset, if result.needsDiagnostic then 1 else 0⟩

end ParserProofs.Runtime.BacktickedIdentifier
