import ParserProofs.IdentifierRecognition

set_option warningAsError true

namespace IdentifierRecognition.FFI

@[extern "kswiftk_lean_identifier_byte_at"]
opaque readByte (source index : USize) : UInt8

@[extern "kswiftk_lean_identifier_spelling"]
opaque readSpelling (source width : USize) : String

@[export kswiftk_lean_identifier_recognition_from_bytes]
def recognize (source count : USize) : UInt64 :=
  let width := scanEnd (fun index => readByte source index.toUSize) 0 count.toNat
  let code :=
    if mightBeKeyword width then
      classify (readSpelling source width.toUSize)
    else 0
  (width.toUInt64 <<< 8) ||| code.toUInt64

end IdentifierRecognition.FFI
