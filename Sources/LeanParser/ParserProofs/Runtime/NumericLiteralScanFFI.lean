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

@[extern "kswiftk_lean_numeric_literal_emit"]
opaque emit (context : USize) (word : UInt64) : BaseIO UInt8

-- The scalar header keeps its 52-bit end, 4-bit kind and 8-bit count.
-- Emit the original packed diagnostic words while the list is still live.
-- @describe borrowedByteEventScan ParserProofs.Runtime.NumericLiteralScanFFI.scan ParserProofs.Runtime.NumericLiteralScanFFI.byteAt ParserProofs.Runtime.NumericLiteralScanFFI.emit
@[export kswiftk_lean_numeric_literal_scan]
def scan (context count start cursor0 : USize) : BaseIO UInt64 := do
  let (kind, endPos, diags) := runScan context count start cursor0
  let stop := UInt64.ofNat endPos
  if stop >= 0x10000000000000 then return 0xFFFFFFFFFFFFFFFF
  let header := (stop <<< 12) ||| (kindCode kind <<< 8)
  if diags.isEmpty then return header
  let size := diags.length
  if size >= 64 then return 0xFFFFFFFFFFFFFFFF
  for diag in diags do
    if diag.rangeStart > 0x0FFFFFFF || diag.rangeEnd > 0x0FFFFFFF then return 0xFFFFFFFFFFFFFFFF
    let word := (UInt64.ofNat diag.variant <<< 60) ||| (UInt64.ofNat diag.code <<< 56) |||
      (UInt64.ofNat diag.rangeStart <<< 28) ||| UInt64.ofNat diag.rangeEnd
    if (← emit context word) == 0 then return 0xFFFFFFFFFFFFFFFF
  return header ||| UInt64.ofNat size

end ParserProofs.Runtime.NumericLiteralScanFFI
