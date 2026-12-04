import ParserProofs.FingerprintIDNormalization

namespace ParserProofs.Runtime.FingerprintIDNormalization

open ParserProofs.FingerprintIDNormalization

structure ScanInput where
  bytes : ByteArray
  exprCount : UInt64
  labelCount : UInt64

structure ScanResult where
  words : Array UInt64

def run (input : ScanInput) : ScanResult :=
  let exprCount := input.exprCount.toNat
  let labelCount := input.labelCount.toNat
  let bytes := input.bytes.toList
  let exprs := parseWords bytes exprCount
  let labels := parseWords (dropBytes bytes (exprCount * 4)) labelCount
  let normalized := normalize exprs labels
  let exprWords := normalized.exprs.flatMap fun item =>
    [if item.isInvalid then 1 else 0, item.number, if item.isFirst then 1 else 0]
  let labelWords := normalized.labels.flatMap fun item =>
    [item.number, if item.isFirst then 1 else 0]
  let all := [exprCount, labelCount] ++ exprWords ++ labelWords
  ⟨(all.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.FingerprintIDNormalization
