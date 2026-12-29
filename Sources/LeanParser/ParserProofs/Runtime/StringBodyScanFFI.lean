import ParserProofs.StringLexicalPlans

set_option warningAsError true

namespace ParserProofs.Runtime.StringBodyScanFFI

@[extern "kswiftk_lean_string_body_scan_byte_at"]
opaque byteAt (context index : USize) : UInt8

@[extern "kswiftk_lean_string_body_scan_scalar_at"]
opaque scalarAt (context index : USize) : UInt32

@[extern "kswiftk_lean_string_body_scan_write"]
opaque writeEvent (context kind start stop : USize) : IO Unit

-- @describe borrowedScalarEventScan ParserProofs.Runtime.StringBodyScanFFI.compute
@[export kswiftk_lean_string_body_scan_compute]
def compute (context count : USize) : IO Unit := do
  let events := sbScanBody (fun i => byteAt context i.toUSize)
    (fun i => scalarAt context i.toUSize) count.toNat
  for (kind, start, stop) in events do
    writeEvent context kind.toUSize start.toUSize stop.toUSize

end ParserProofs.Runtime.StringBodyScanFFI
