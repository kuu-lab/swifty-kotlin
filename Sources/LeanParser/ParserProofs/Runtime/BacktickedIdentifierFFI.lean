import ParserProofs.BacktickedIdentifier

set_option warningAsError true

namespace BacktickedIdentifier.FFI

@[extern "kswiftk_lean_backticked_identifier_byte"]
private opaque byteAt (base count index : USize) : UInt8

@[export kswiftk_lean_backticked_identifier_scan]
def scanBytes (base count start : USize) : UInt64 :=
  let result := scan (fun index => byteAt base count index.toUSize) start.toNat (count.toNat - start.toNat)
  let diagnostic : UInt64 := if result.needsDiagnostic then 1 else 0
  (result.endOffset.toUInt64 <<< 1) ||| diagnostic

end BacktickedIdentifier.FFI
