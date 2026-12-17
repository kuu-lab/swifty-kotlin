/-
Byte-array @JvmRecord validation planning for the generated word binding.
-/
import ParserProofs.JVMTypeCheckSelectionAndValidation

namespace ParserProofs.Runtime.JvmRecordValidation

structure ScanInput where
  bytes : ByteArray
  paramCount : UInt64
  superCount : UInt64
  propertyCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let plan := ParserProofs.JvmRecordValidation.diagnostics
    input.bytes.toList input.paramCount.toNat input.superCount.toNat input.propertyCount.toNat
  let diagnosticCount := plan.length / 2
  ⟨((UInt64.ofNat diagnosticCount) :: plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.JvmRecordValidation
