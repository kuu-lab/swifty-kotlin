import ParserProofs.BacktickedIdentifier

namespace BacktickedIdentifier.FFI

@[extern "kswiftk_lean_backticked_identifier_byte_at"]
opaque byteAt (context offset : USize) : UInt8

/-- The lowest bit requests a diagnostic. The upper bits hold the consumed width. -/
@[export kswiftk_lean_backticked_identifier_scan]
def scanBody (context count : USize) : UInt64 :=
  let result := scan (fun offset => byteAt context offset.toUSize) 0 count.toNat
  result.endOffset.toUInt64 * 2 + (if result.needsDiagnostic then 1 else 0)

end BacktickedIdentifier.FFI
