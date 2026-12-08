import Std.Data.HashMap
import ParserProofs.FingerprintIDNormalization

set_option warningAsError true

namespace ParserProofs.Runtime.FingerprintIDNormalization

open ParserProofs.FingerprintIDNormalization

structure ScanInput where
  bytes : ByteArray
  exprCount : UInt64
  labelCount : UInt64

structure ScanResult where
  words : Array UInt64

private def readU32LE (bytes : ByteArray) (offset : Nat) : Nat :=
  (bytes.get! offset).toNat +
  (bytes.get! (offset + 1)).toNat * 256 +
  (bytes.get! (offset + 2)).toNat * 65536 +
  (bytes.get! (offset + 3)).toNat * 16777216

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let exprCount := input.exprCount.toNat
  let labelCount := input.labelCount.toNat
  let bytes := input.bytes
  let totalBytes := bytes.size

  let mut out : Array UInt64 := Array.mkEmpty (2 + exprCount * 3 + labelCount * 2)
  out := out.push (UInt64.ofNat exprCount)
  out := out.push (UInt64.ofNat labelCount)

  let mut exprMap : Std.HashMap Nat Nat := {}
  let mut exprNext : Nat := 0
  for i in [0:exprCount] do
    let off := i * 4
    if off + 4 > totalBytes then
      break
    let raw := readU32LE bytes off
    if raw == 4294967295 then
      out := out.push 1
      out := out.push 0
      out := out.push 0
    else
      match exprMap[raw]? with
      | some num =>
        out := out.push 0
        out := out.push (UInt64.ofNat num)
        out := out.push 0
      | none =>
        let num := exprNext
        exprMap := exprMap.insert raw num
        exprNext := exprNext + 1
        out := out.push 0
        out := out.push (UInt64.ofNat num)
        out := out.push 1

  let labelBase := exprCount * 4
  let mut labelMap : Std.HashMap Nat Nat := {}
  let mut labelNext : Nat := 0
  for i in [0:labelCount] do
    let off := labelBase + i * 4
    if off + 4 > totalBytes then
      break
    let raw := readU32LE bytes off
    match labelMap[raw]? with
    | some num =>
      out := out.push (UInt64.ofNat num)
      out := out.push 0
    | none =>
      let num := labelNext
      labelMap := labelMap.insert raw num
      labelNext := labelNext + 1
      out := out.push (UInt64.ofNat num)
      out := out.push 1

  return ⟨out⟩

end ParserProofs.Runtime.FingerprintIDNormalization
