/-
Byte-array first-diagnostic selection for the generated word binding.
-/
import ParserProofs.OptInFirstDiagnostics

namespace ParserProofs.Runtime.OptInFirstDiagnostics

structure ScanInput where
  bytes : ByteArray
  requirementCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let plan := ParserProofs.OptInFirstDiagnostics.choose input.bytes.toList input.requirementCount.toNat
  ⟨((UInt64.ofNat (plan.length / 2)) :: plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.OptInFirstDiagnostics
