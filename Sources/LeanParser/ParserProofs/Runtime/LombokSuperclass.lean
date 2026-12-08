import ParserProofs.LombokSignatureSelection

namespace ParserProofs.Runtime.LombokSuperclass

open ParserProofs.LombokSignatureSelection

structure ScanInput where
  kinds : Array UInt64

structure ScanResult where
  indexPlusOne : UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let selected := firstSuperclass (input.kinds.toList.map Kind.fromCode)
  ⟨selected.elim 0 (fun index => UInt64.ofNat (index + 1))⟩


end ParserProofs.Runtime.LombokSuperclass
