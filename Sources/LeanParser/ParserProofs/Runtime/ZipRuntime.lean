import ParserProofs.KlibBinary
import Init.Data.SInt.Basic

set_option warningAsError true

namespace ParserProofs.Runtime.ZipCompressionPlan

structure Request where
  method : UInt16

structure Result where
  action : ParserProofs.ZipCompressionPlan.Action

-- @describe scalar ParserProofs.Runtime.ZipCompressionPlan.run
def run (request : Request) : Result :=
  ⟨ParserProofs.ZipCompressionPlan.action request.method.toNat⟩

end ParserProofs.Runtime.ZipCompressionPlan

namespace ParserProofs.Runtime.ZipDirectoryFFI

open ParserProofs.ZipDirectory

-- The host archive is immutable for the duration of the call.
@[extern "kswiftk_lean_zip_read_byte"]
opaque readByte (context : USize) (offset : UInt64) : UInt8

@[extern "kswiftk_lean_zip_emit_entry"]
opaque emitEntry (context : USize) (nameStart nameStop dataStart dataStop : UInt64)
    (method : UInt16) (crc uncompressedSize : UInt32) : IO Unit

@[extern "kswiftk_lean_zip_set_error_name"]
opaque setErrorName (context : USize) (start stop : UInt64) : IO Unit

-- @describe borrowedByteEventScan ParserProofs.Runtime.ZipDirectoryFFI.decodeDirectory ParserProofs.Runtime.ZipDirectoryFFI.readByte ParserProofs.Runtime.ZipDirectoryFFI.emitEntry ParserProofs.Runtime.ZipDirectoryFFI.setErrorName
@[export kswiftk_lean_zip_decode]
def decodeDirectory (context : USize) (size entryLimit totalLimit : UInt64) : IO UInt64 := do
  let input : Input := ⟨size.toNat, fun offset => readByte context (UInt64.ofNat offset)⟩
  let limits : Limits := ⟨entryLimit.toInt64.toInt, totalLimit.toInt64.toInt⟩
  -- Status codes are consumed by LeanParser.decodeZipDirectory.
  match decode input limits with
  | .ok entries =>
    for entry in entries do
      emitEntry context
        (UInt64.ofNat entry.name.start) (UInt64.ofNat entry.name.stop)
        (UInt64.ofNat entry.payload.start) (UInt64.ofNat entry.payload.stop)
        (UInt16.ofNat entry.method) (UInt32.ofNat entry.crc) (UInt32.ofNat entry.uncompressedSize)
    return 0
  | .error .notZip => return 1
  | .error .truncated => return 2
  | .error .multiDisk => return 3
  | .error .zip64 => return 4
  | .error (.corruptLocalHeader name) =>
    setErrorName context (UInt64.ofNat name.start) (UInt64.ofNat name.stop)
    return 5
  | .error (.entryExpansionLimit name) =>
    setErrorName context (UInt64.ofNat name.start) (UInt64.ofNat name.stop)
    return 6
  | .error .totalExpansionLimit => return 7

end ParserProofs.Runtime.ZipDirectoryFFI
