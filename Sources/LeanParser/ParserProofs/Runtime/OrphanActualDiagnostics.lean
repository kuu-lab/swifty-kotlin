import ParserProofs.OrphanActualDiagnostics

namespace ParserProofs.Runtime.OrphanActualDiagnostics

open ParserProofs.OrphanActualDiagnostics

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let mut indices := #[]
  for i in [:input.bytes.size] do
    let flags := input.bytes[i]!
    let hasBit (mask : UInt8) := flags &&& mask != 0
    if shouldDiagnose (hasBit 1) (hasBit 2) (hasBit 4) (hasBit 8) then
      indices := indices.push (UInt64.ofNat i)
  return ⟨indices⟩

theorem run_preserves_diagnostic_order :
    (run ⟨⟨#[0, 1, 3, 5, 1, 9, 1]⟩⟩).words = #[1, 4, 6] := by native_decide

end ParserProofs.Runtime.OrphanActualDiagnostics
