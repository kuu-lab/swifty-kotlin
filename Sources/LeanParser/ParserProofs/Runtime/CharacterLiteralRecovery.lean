/-
Record-shaped character literal recovery scan for the generated word binding.
-/
import ParserProofs.CharacterLiteralRecovery

namespace ParserProofs.Runtime.CharacterLiteralRecovery

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  consumed : UInt64
  closed : UInt8

def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes
  let (consumed, closed) := CharacterLiteralRecovery.scan (fun index => bytes.get! index) 0 bytes.size
  ⟨UInt64.ofNat consumed, if closed then 1 else 0⟩

end ParserProofs.Runtime.CharacterLiteralRecovery
