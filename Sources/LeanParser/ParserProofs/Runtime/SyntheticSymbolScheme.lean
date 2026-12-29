import ParserProofs.SyntheticSymbolScheme

namespace ParserProofs.Runtime.SyntheticSymbolScheme

structure ScanInput where
  mode : UInt64
  kind : UInt64
  originalSign : UInt64
  magnitude : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let plan := if input.mode == 0 then
    ParserProofs.SyntheticSymbolScheme.encodeSigned input.kind.toNat input.originalSign.toNat input.magnitude.toNat
  else
    ParserProofs.SyntheticSymbolScheme.decode input.originalSign.toNat input.magnitude.toNat
  ⟨(plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.SyntheticSymbolScheme
