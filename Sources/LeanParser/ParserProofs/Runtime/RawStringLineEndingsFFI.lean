import ParserProofs.RawStringLineEndings

namespace RawStringLineEndings.FFI

@[export kswiftk_lean_normalize_raw_string_line_endings]
def normalize (bytes : ByteArray) : ByteArray :=
  RawStringLineEndings.normalize bytes

end RawStringLineEndings.FFI
