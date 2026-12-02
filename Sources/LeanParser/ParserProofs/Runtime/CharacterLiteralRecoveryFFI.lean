import ParserProofs.CharacterLiteralRecovery

set_option warningAsError true

namespace CharacterLiteralRecovery.FFI

@[extern "kswiftk_lean_character_literal_byte_at"]
opaque byteAt (buffer index : USize) : UInt8

@[export kswiftk_lean_character_literal_recovery_from_bytes]
def recover (buffer count : USize) : UInt64 :=
  let (consumed, closed) := scan (fun index => byteAt buffer index.toUSize) 0 count.toNat
  UInt64.ofNat (consumed * 2 + closed.toNat)

end CharacterLiteralRecovery.FFI
