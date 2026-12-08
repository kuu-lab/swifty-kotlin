/- Property inclusion index selection for the generated scan binding. -/
import ParserProofs.LombokPropertySelection

namespace ParserProofs.Runtime.LombokPropertySelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨(ParserProofs.LombokPropertySelection.plan input.bytes.toList).map UInt64.ofNat |>.toArray⟩

end ParserProofs.Runtime.LombokPropertySelection
