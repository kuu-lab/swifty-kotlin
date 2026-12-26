import ParserProofs.LiteralScanAndTemplatePlans

set_option warningAsError true

namespace ParserProofs.Runtime.NumericLiteralScanFFI

open ParserProofs.NumericLiteralScan

@[extern "kswiftk_lean_numeric_literal_byte_at"]
opaque byteAt (buffer index : USize) : UInt8

def makeInput (buffer count : USize) : ByteInput :=
  ⟨count.toNat, fun index => (byteAt buffer index.toUSize).toNat⟩

def kindCode : NumericKind → UInt64
  | .intLiteral => 0
  | .longLiteral => 1
  | .ulongLiteral => 2
  | .uintLiteral => 3
  | .floatLiteral => 4
  | .doubleLiteral => 5

def runScan (buffer count start cursor0 : USize) : NumericKind × Nat × List NumDiag :=
  scanNumericLiteral (makeInput buffer count) start.toNat cursor0.toNat

/-- Packed header: endPos in bits 12+, kind in bits 8-11, diag count in bits 0-7. -/
@[export kswiftk_lean_numeric_literal_scan_header]
def scanHeader (buffer count start cursor0 : USize) : UInt64 :=
  let (kind, endPos, diags) := runScan buffer count start cursor0
  (UInt64.ofNat endPos <<< 12) ||| (kindCode kind <<< 8) ||| UInt64.ofNat diags.length

/-- Packed diagnostic: variant in bits 60+, code in bits 56-59, rangeStart in bits 28-55,
    rangeEnd in bits 0-27. Returns UInt64 max when the index is out of range. -/
@[export kswiftk_lean_numeric_literal_scan_diag]
def scanDiag (buffer count start cursor0 index : USize) : UInt64 :=
  let (_, _, diags) := runScan buffer count start cursor0
  match diags[index.toNat]? with
  | some diag =>
    (UInt64.ofNat diag.variant <<< 60) ||| (UInt64.ofNat diag.code <<< 56) ||| (UInt64.ofNat diag.rangeStart <<< 28) ||| UInt64.ofNat diag.rangeEnd
  | none => 18446744073709551615

end ParserProofs.Runtime.NumericLiteralScanFFI
