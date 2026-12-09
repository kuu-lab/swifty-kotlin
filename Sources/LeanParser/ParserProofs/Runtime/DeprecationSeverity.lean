import ParserProofs.DeprecationSeverity

namespace ParserProofs.Runtime.DeprecationSeverity

structure ScanInput where
  apiVersion : UInt64
  explicitLevel : UInt64
  thresholdsPresent : UInt64
  warningSince : UInt64
  errorSince : UInt64
  hiddenSince : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨#[UInt64.ofNat (ParserProofs.DeprecationSeverity.chooseSeverity
    input.apiVersion.toNat input.explicitLevel.toNat input.thresholdsPresent.toNat
    input.warningSince.toNat input.errorSince.toNat input.hiddenSince.toNat)]⟩

end ParserProofs.Runtime.DeprecationSeverity
