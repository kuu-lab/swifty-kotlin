import ParserProofs.WasmCodeDataSections

namespace ParserProofs.Runtime.WasmCodeDataSectionsFFI

open ParserProofs.WasmCodeDataSections

private def readBodies (lengths : Array UInt64) (payload : ByteArray) :
    Option (List (Option ByteArray)) := do
  let mut start := 0
  let mut bodies := []
  for length in lengths do
    if length == 0xFFFFFFFFFFFFFFFF then
      bodies := none :: bodies
    else
      let stop := start + length.toNat
      if stop > payload.size then return ← none
      bodies := some (payload.extract start stop) :: bodies
      start := stop
  if start != payload.size then return ← none
  return bodies.reverse

private def readSegments (words : Array UInt64) (payload : ByteArray) :
    Option (List (Int × ByteArray)) := do
  if words.size % 2 != 0 then return ← none
  let mut start := 0
  let mut segments := []
  for i in [:words.size / 2] do
    let offset := words[2 * i]!.toInt64.toInt
    let stop := start + words[2 * i + 1]!.toNat
    if stop > payload.size then return ← none
    segments := (offset, payload.extract start stop) :: segments
    start := stop
  if start != payload.size then return ← none
  return segments.reverse

-- Code words contain one length per function (UINT64_MAX denotes a missing body).
-- Data words contain pairs of signed offset bits and byte length. Payloads are packed in order.
@[export kswiftk_lean_wasm_code_data_encode]
def encode (sectionID : UInt8) (words : Array UInt64) (payload : ByteArray) : Option ByteArray :=
  match sectionID with
  | 10 => (readBodies words payload).map encodeCode
  | 11 => (readSegments words payload).map fun segments => (encodeData segments).getD ByteArray.empty
  | _ => none

end ParserProofs.Runtime.WasmCodeDataSectionsFFI
